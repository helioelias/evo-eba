# Script de Instalacao e Configuracao Interativa - Evolution API
# Execute este script em um terminal PowerShell como ADMINISTRADOR.

$ErrorActionPreference = "Stop"

# 1. Verificar privilegios de Administrador
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Error "Este script precisa ser executado como Administrador. Por favor, abra o PowerShell como Administrador e tente novamente."
    exit
}

Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host "Instalacao e Configuracao da Evolution API" -ForegroundColor Cyan
Write-Host "=========================================================" -ForegroundColor Cyan

# 2. Verificar e atualizar o Node.js se necessario
$minNodeVersion = [version]"20.18.1"
$nodeInstalled = $false
$needsUpgrade = $false
$nodeVersionRaw = ""

if (Get-Command node -ErrorAction SilentlyContinue) {
    $nodeInstalled = $true
    $nodeVersionRaw = node -v
    $nodeVersionClean = $nodeVersionRaw.TrimStart('v')
    
    # Tratamento de versoes nao convencionais ou nulas
    if ($nodeVersionClean -match "^[0-9]+\.[0-9]+\.[0-9]+") {
        $nodeVersion = [version]$Matches[0]
        if ($nodeVersion -lt $minNodeVersion) {
            $needsUpgrade = $true
        }
    }
}

if (-not $nodeInstalled) {
    Write-Host ""
    Write-Host "[1/6] Node.js nao detectado. Instalando Node.js LTS mais recente via Winget..." -ForegroundColor Yellow
    try {
        Start-Process winget -ArgumentList "install OpenJS.NodeJS.LTS --silent --accept-source-agreements --accept-package-agreements" -NoNewWindow -Wait
        Write-Host "[OK] Node.js instalado com sucesso!" -ForegroundColor Green
        Write-Host ""
        Write-Host "[ATENCAO] Por favor, feche e abra novamente este terminal PowerShell para carregar o Node.js e execute o script de novo." -ForegroundColor Yellow
        exit
    } catch {
        Write-Error "Falha ao instalar o Node.js automaticamente. Instale o Node.js LTS manualmente (nodejs.org) e execute o script novamente."
        exit
    }
} elseif ($needsUpgrade) {
    Write-Host ""
    Write-Host "[1/6] Versao do Node.js atual ($nodeVersionRaw) esta desatualizada (Recomendado >= v$minNodeVersion para a v2.x da API)." -ForegroundColor Yellow
    Write-Host "Forcando instalacao da versao LTS mais recente do Node.js via Winget..." -ForegroundColor Yellow
    try {
        # Usa 'install' com '--force' para sobrepor a instalacao anterior que nao veio do Winget
        $proc = Start-Process winget -ArgumentList "install OpenJS.NodeJS.LTS --force --silent --accept-source-agreements --accept-package-agreements" -NoNewWindow -Wait -PassThru
        if ($proc.ExitCode -ne 0 -and $proc.ExitCode -ne 3010) { # 3010 significa sucesso com reinicializacao pendente no instalador Windows
            throw "Erro na execucao do Winget (Codigo de Saida: $($proc.ExitCode))"
        }
        Write-Host "[OK] Instalacao/Atualizacao do Node.js concluida!" -ForegroundColor Green
        Write-Host ""
        Write-Host "[ATENCAO] Por favor, feche e abra novamente este terminal PowerShell para aplicar a nova versao do Node.js e execute o script de novo." -ForegroundColor Yellow
        exit
    } catch {
        Write-Warning "Falha ao forcar atualizacao do Node.js automaticamente via Winget: $_"
        Write-Warning "A instalacao prosseguira com a versao atual ($nodeVersionRaw), mas problemas de compatibilidade ou warnings do npm podem ocorrer."
    }
} else {
    Write-Host ""
    Write-Host "[OK] Node.js detectado na versao compativel: $nodeVersionRaw" -ForegroundColor Green
}

# 3. Instalar dependencias de producao
Write-Host ""
Write-Host "[2/6] Garantindo que nao existam processos travados e limpando pastas..." -ForegroundColor Yellow

# Para qualquer servico anterior para liberar os arquivos
try {
    Stop-Service -Name "EvolutionAPI" -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
} catch {}

# Encerra processos do node residuais para evitar o erro EBUSY de arquivos travados
try {
    Stop-Process -Name node -Force -ErrorAction SilentlyContinue
} catch {}

# Limpa a pasta node_modules para evitar conflitos de build (como o erro do esbuild)
$nodeModulesPath = Join-Path $PSScriptRoot "node_modules"
if (Test-Path $nodeModulesPath) {
    Write-Host "Limpando node_modules antigo..." -ForegroundColor Yellow
    try {
        Remove-Item -Path $nodeModulesPath -Recurse -Force -ErrorAction SilentlyContinue
    } catch {
        Write-Warning "Nao foi possivel excluir alguns arquivos na pasta node_modules. Se a instalacao falhar, delete a pasta node_modules manualmente e tente novamente."
    }
}

Write-Host "`nInstalando dependencias de producao limpas..." -ForegroundColor Yellow
try {
    npm install --omit=dev --no-audit --no-fund
    Write-Host "[OK] Dependencias de producao instaladas!" -ForegroundColor Green
} catch {
    Write-Error "Falha ao instalar dependencias. Certifique-se de estar conectado a internet."
    exit
}

# 4. Assistente de Configuracao do Banco de Dados no .env
Write-Host ""
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host "[3/5] Assistente de Configuracao do Banco de Dados" -ForegroundColor Cyan
Write-Host "=========================================================" -ForegroundColor Cyan

Write-Host "Escolha o banco de dados:" -ForegroundColor Gray
Write-Host "1 - PostgreSQL (Padrao)" -ForegroundColor Gray
Write-Host "2 - MySQL" -ForegroundColor Gray
$dbChoice = Read-Host "Opcao (1 ou 2)"

if ($dbChoice -eq "2") {
    $dbType = "mysql"
    $defaultPort = "3306"
} else {
    $dbType = "postgresql"
    $defaultPort = "5432"
}

$dbHost = Read-Host "Digite o IP/Host do Banco de Dados (Padrao: localhost)"
if ([string]::IsNullOrWhiteSpace($dbHost)) { $dbHost = "localhost" }

$dbPort = Read-Host "Digite a Porta do Banco de Dados (Padrao: $defaultPort)"
if ([string]::IsNullOrWhiteSpace($dbPort)) { $dbPort = $defaultPort }

$dbUser = Read-Host "Digite o Usuario do Banco de Dados (Padrao: postgres)"
if ([string]::IsNullOrWhiteSpace($dbUser)) { $dbUser = "postgres" }

$dbPass = Read-Host "Digite a Senha do Banco de Dados"
if ([string]::IsNullOrWhiteSpace($dbPass)) {
    Write-Warning "Senha em branco inserida. Se o banco exigir senha, a conexao falhara."
}

$dbName = Read-Host "Digite o Nome da Base de Dados (Padrao: evolution_db)"
if ([string]::IsNullOrWhiteSpace($dbName)) { $dbName = "evolution_db" }

# Construcao da String de Conexao
if ($dbType -eq "postgresql") {
    $connectionUri = "postgresql://${dbUser}:${dbPass}@${dbHost}:${dbPort}/${dbName}?schema=public"
} else {
    $connectionUri = "mysql://${dbUser}:${dbPass}@${dbHost}:${dbPort}/${dbName}"
}

# Atualizar o arquivo .env com os dados obtidos
$envPath = Join-Path $PSScriptRoot ".env"
$envExamplePath = Join-Path $PSScriptRoot ".env.example"

if (-not (Test-Path $envPath)) {
    if (Test-Path $envExamplePath) {
        Copy-Item -Path $envExamplePath -Destination $envPath -Force
        Write-Host "Criado arquivo .env a partir de .env.example" -ForegroundColor Gray
    } else {
        Write-Error "O arquivo de exemplo .env.example nao foi localizado no diretorio atual."
        exit
    }
}

if (Test-Path $envPath) {
    $content = Get-Content $envPath
    
    # Atualiza o provider e a string de conexao no arquivo .env
    $content = $content -replace "DATABASE_PROVIDER=.*", "DATABASE_PROVIDER=$dbType"
    $content = $content -replace "DATABASE_CONNECTION_URI=.*", "DATABASE_CONNECTION_URI='$connectionUri'"
    
    $content | Set-Content $envPath
    Write-Host "[OK] Arquivo .env configurado com sucesso!" -ForegroundColor Green
} else {
    Write-Error "O arquivo .env nao foi localizado no diretorio atual."
    exit
}

# 5. Executar migracoes do banco
Write-Host ""
Write-Host "[4/6] Sincronizando o banco de dados..." -ForegroundColor Yellow
try {
    $env:DATABASE_PROVIDER = $dbType
    npm run db:generate
    npm run db:deploy:win
    Write-Host "[OK] Banco de dados estruturado com sucesso!" -ForegroundColor Green
} catch {
    Write-Error "Falha ao rodar as migracoes. Verifique se o seu servidor do banco de dados esta online e se as credenciais digitadas estao corretas."
    exit
}

# 6. Inicializacao Temporaria e Pareamento do WhatsApp (QR Code)
Write-Host ""
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host "[5/6] Conexao Inicial do WhatsApp (Leitura do QR Code)" -ForegroundColor Cyan
Write-Host "=========================================================" -ForegroundColor Cyan

Write-Host "Iniciando a API temporariamente para leitura do QR Code..." -ForegroundColor Yellow
$tempProcess = $null
try {
    $nodePath = (Get-Command node).Source
    $scriptMain = Join-Path $PSScriptRoot "dist\main.js"
    
    # Inicia a API em uma nova janela de console visivel para o usuario poder acompanhar os logs
    $tempProcess = Start-Process "$nodePath" -ArgumentList "$scriptMain" -WorkingDirectory $PSScriptRoot -PassThru
    
    Write-Host ""
    Write-Host "ATENCAO: Uma nova janela do console preta foi aberta executando a API." -ForegroundColor Yellow
    Write-Host "1. Abra o painel (http://localhost:3000) ou execute seu script de criacao de instancia." -ForegroundColor Gray
    Write-Host "2. Escaneie o QR Code que sera exibido no painel ou na nova janela do console." -ForegroundColor Gray
    Write-Host "3. Quando o status indicar que o WhatsApp esta CONECTADO, volte aqui." -ForegroundColor Gray
    Write-Host ""
    
    Read-Host "Pressione ENTER neste console APOS parear o celular para prosseguir com a instalacao do servico"
} catch {
    Write-Warning "Falha ao iniciar o processo temporario da API: $_"
} finally {
    if ($null -ne $tempProcess) {
        Write-Host "Encerrando processo temporario..." -ForegroundColor Yellow
        try {
            Stop-Process -Id $tempProcess.Id -Force -ErrorAction SilentlyContinue
            Write-Host "[OK] Processo temporario encerrado com sucesso." -ForegroundColor Green
        } catch {}
    }
}

# 7. Criar Servico do Windows (Opcional)
Write-Host ""
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host "[6/6] Configurar como Servico do Windows" -ForegroundColor Cyan
Write-Host "=========================================================" -ForegroundColor Cyan

$serviceChoice = Read-Host "Deseja instalar a Evolution API como Servico do Windows? (S/N)"
$runAsService = $false

if ($serviceChoice -eq "S" -or $serviceChoice -eq "s") {
    Write-Host ""
    Write-Host "Configurando servico com NSSM..." -ForegroundColor Yellow
    
    # Instalar NSSM via Winget se nao existir
    if (-not (Get-Command nssm -ErrorAction SilentlyContinue)) {
        Write-Host "Instalando NSSM (Non-Sucking Service Manager) via Winget..." -ForegroundColor Yellow
        try {
            Start-Process winget -ArgumentList "install NSSM.NSSM --silent --accept-source-agreements --accept-package-agreements" -NoNewWindow -Wait
            
            # Recarrega o PATH do sistema no console atual
            $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
        } catch {
            Write-Warning "Nao foi possivel instalar o NSSM automaticamente. O servico do Windows nao pode ser criado."
        }
    }
    
    # Registra o Servico usando o NSSM
    if (Get-Command nssm -ErrorAction SilentlyContinue) {
        try {
            # Limpa qualquer instalacao anterior com o mesmo nome para evitar erros
            nssm remove "EvolutionAPI" confirm -ErrorAction SilentlyContinue | Out-Null
            
            $nodePath = (Get-Command node).Source
            $scriptMain = Join-Path $PSScriptRoot "dist\main.js"
            
            # Cria o servico
            nssm install "EvolutionAPI" "$nodePath" "$scriptMain" | Out-Null
            nssm set "EvolutionAPI" AppDirectory "$PSScriptRoot" | Out-Null
            nssm set "EvolutionAPI" AppEnvironmentExtra "DATABASE_PROVIDER=$dbType" | Out-Null
            nssm set "EvolutionAPI" Start SERVICE_AUTO_START | Out-Null
            
            # Inicia o servico
            nssm start "EvolutionAPI" | Out-Null
            
            Write-Host "[OK] Servico 'EvolutionAPI' registrado e iniciado!" -ForegroundColor Green
            Write-Host "A API rodara silenciosamente em segundo plano nas inicializacoes do sistema." -ForegroundColor Gray
            $runAsService = $true
        } catch {
            Write-Warning "Erro ao tentar registrar o servico no SCM do Windows."
        }
    } else {
        Write-Warning "Executavel NSSM nao encontrado no PATH do sistema. Servico nao configurado."
    }
}

# 7. Conclusao
Write-Host ""
Write-Host "=========================================================" -ForegroundColor Green
Write-Host "Instalacao e Configuracao Concluidas com Sucesso!" -ForegroundColor Green
Write-Host "=========================================================" -ForegroundColor Green

if (-not $runAsService) {
    $runNow = Read-Host "Deseja iniciar a Evolution API em primeiro plano agora? (S/N)"
    if ($runNow -eq "S" -or $runNow -eq "s") {
        Write-Host ""
        Write-Host "Iniciando a API em modo de producao..." -ForegroundColor Yellow
        npm run start:prod
    } else {
        Write-Host ""
        Write-Host "Para iniciar a API futuramente, navegue ate esta pasta e execute: npm run start:prod" -ForegroundColor Gray
    }
}
