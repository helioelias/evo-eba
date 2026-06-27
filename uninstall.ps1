# Script de Desinstalacao e Limpeza - Evolution API
# Execute este script em um terminal PowerShell como ADMINISTRADOR.

$ErrorActionPreference = "Stop"

# 1. Verificar privilegios de Administrador
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Error "Este script precisa ser executado como Administrador. Por favor, abra o PowerShell como Administrador e tente novamente."
    exit
}

Write-Host "=========================================================" -ForegroundColor Yellow
Write-Host "Iniciando a Desinstalacao e Limpeza da Evolution API" -ForegroundColor Yellow
Write-Host "=========================================================" -ForegroundColor Yellow

$confirm = Read-Host "Isso removera o Servico do Windows, o Banco de Dados local e a pasta node_modules. Deseja continuar? (S/N)"
if ($confirm -ne "S" -and $confirm -ne "s") {
    Write-Host "Cancelado pelo usuario."
    exit
}

# 2. Parar e Remover o Servico do Windows se ele existir
if (Get-Command nssm -ErrorAction SilentlyContinue) {
    Write-Host ""
    Write-Host "Parando e removendo o Servico do Windows 'EvolutionAPI'..." -ForegroundColor Yellow
    try {
        nssm stop "EvolutionAPI" -ErrorAction SilentlyContinue | Out-Null
        nssm remove "EvolutionAPI" confirm -ErrorAction SilentlyContinue | Out-Null
        Write-Host "[OK] Servico 'EvolutionAPI' removido!" -ForegroundColor Green
    } catch {
        Write-Warning "Falha ao remover o servico 'EvolutionAPI' usando o NSSM."
    }
} else {
    Write-Host ""
    Write-Host "NSSM nao localizado no PATH. Tentando remover via comando sc do Windows..." -ForegroundColor Yellow
    try {
        stop-service -Name "EvolutionAPI" -ErrorAction SilentlyContinue | Out-Null
        sc.exe delete "EvolutionAPI" | Out-Null
        Write-Host "[OK] Servico removido via SCM." -ForegroundColor Green
    } catch {
        Write-Host "Nenhum servico 'EvolutionAPI' localizado para remover." -ForegroundColor Gray
    }
}

# 3. Ler o .env para obter credenciais do banco e remove-lo
$envPath = Join-Path $PSScriptRoot ".env"
Write-Host ""
$shouldDrop = $false
$dbUser = ""
$dbPass = ""
$dbHost = ""
$dbPort = ""
$dbName = ""

if (Test-Path $envPath) {
    Write-Host "Lendo credenciais do arquivo .env..." -ForegroundColor Yellow
    $envContent = Get-Content $envPath
    
    $dbProvider = ""
    $dbUri = ""
    
    foreach ($line in $envContent) {
        if ($line -match "^DATABASE_PROVIDER=(.*)") {
            $dbProvider = $Matches[1].Trim("'").Trim('"')
        }
        if ($line -match "^DATABASE_CONNECTION_URI=(.*)") {
            $dbUri = $Matches[1].Trim("'").Trim('"')
        }
    }
    
    if ($dbProvider -eq "postgresql" -and -not [string]::IsNullOrWhiteSpace($dbUri)) {
        # Extrai credenciais do PostgreSQL URI: postgresql://user:pass@host:port/dbname
        if ($dbUri -match "postgresql://([^:]+):([^@]+)@([^:/]+):?([0-9]*)/([^?]+)") {
            $dbUser = $Matches[1]
            $dbPass = $Matches[2]
            $dbHost = $Matches[3]
            $dbPort = $Matches[4]
            $dbName = $Matches[5]
            
            if ([string]::IsNullOrWhiteSpace($dbPort)) { $dbPort = "5432" }
            $shouldDrop = $true
        }
    } elseif ($dbProvider -eq "mysql" -and -not [string]::IsNullOrWhiteSpace($dbUri)) {
        Write-Warning "Banco MySQL detectado no .env. Por favor, apague a base de dados '$dbUri' manualmente no seu gerenciador de banco MySQL."
    }
} else {
    Write-Host ""
    Write-Host "Arquivo .env nao localizado para obter credenciais automaticamente." -ForegroundColor Yellow
    $manualChoice = Read-Host "Deseja fornecer as credenciais para apagar o banco PostgreSQL? (S/N)"
    if ($manualChoice -eq "S" -or $manualChoice -eq "s") {
        $dbUser = Read-Host "Digite o Usuario do Banco de Dados (Padrao: eba)"
        if ([string]::IsNullOrWhiteSpace($dbUser)) { $dbUser = "eba" }
        $dbPass = Read-Host "Digite a Senha do Banco de Dados (Padrao: eba)"
        if ([string]::IsNullOrWhiteSpace($dbPass)) { $dbPass = "eba" }
        $dbHost = Read-Host "Digite o Host (Padrao: localhost)"
        if ([string]::IsNullOrWhiteSpace($dbHost)) { $dbHost = "localhost" }
        $dbPort = Read-Host "Digite a Porta (Padrao: 5432)"
        if ([string]::IsNullOrWhiteSpace($dbPort)) { $dbPort = "5432" }
        $dbName = Read-Host "Digite o Nome do Banco (Padrao: evolution_db)"
        if ([string]::IsNullOrWhiteSpace($dbName)) { $dbName = "evolution_db" }
        $shouldDrop = $true
    }
}

if ($shouldDrop) {
    # Tenta criar um .env temporario se ele foi deletado mas o usuario inseriu dados manuais
    $createdTempEnv = $false
    if (-not (Test-Path $envPath)) {
        Write-Host "Criando arquivo .env temporario para o Prisma..." -ForegroundColor Gray
        $tempUri = "postgresql://${dbUser}:${dbPass}@${dbHost}:${dbPort}/${dbName}?schema=public"
        "DATABASE_PROVIDER=postgresql`nDATABASE_CONNECTION_URI='$tempUri'" | Set-Content $envPath
        $createdTempEnv = $true
    }
    
    # 1. Tentar resetar via Prisma (Mais garantido e limpa tabelas sem precisar de dropdb no PATH)
    $prismaResetSuccess = $false
    Write-Host "Zerando tabelas e limpando dados do banco via Prisma..." -ForegroundColor Yellow
    try {
        $env:DATABASE_PROVIDER = "postgresql"
        $proc = Start-Process node -ArgumentList "runWithProvider.js `"npx prisma db push --force-reset --schema prisma/DATABASE_PROVIDER-schema.prisma`"" -WorkingDirectory $PSScriptRoot -NoNewWindow -Wait -PassThru
        if ($proc.ExitCode -eq 0) {
            Write-Host "[OK] Banco de dados limpo com sucesso via Prisma!" -ForegroundColor Green
            $prismaResetSuccess = $true
        } else {
            Write-Warning "O comando Prisma falhou com codigo de saida: $($proc.ExitCode)"
        }
    } catch {
        Write-Warning "Nao foi possivel resetar o banco via Prisma: $_"
    }
    
    # Remove o .env temporario se foi criado
    if ($createdTempEnv) {
        Remove-Item -Path $envPath -Force -ErrorAction SilentlyContinue
    }
    
    # 2. Tentar remover a base por completo usando o dropdb
    Write-Host "Localizando utilitario dropdb do PostgreSQL para remocao completa..." -ForegroundColor Yellow
    $dropdbPath = "dropdb"
    if (-not (Get-Command dropdb -ErrorAction SilentlyContinue)) {
        $pgBaseDir = "C:\Program Files\PostgreSQL"
        if (Test-Path $pgBaseDir) {
            $binDirs = Get-ChildItem -Path $pgBaseDir -Directory | ForEach-Object { Join-Path $_.FullName "bin" }
            foreach ($binDir in $binDirs) {
                $candidate = Join-Path $binDir "dropdb.exe"
                if (Test-Path $candidate) {
                    $dropdbPath = $candidate
                    break
                }
            }
        }
    }
    
    Write-Host "Removendo banco de dados PostgreSQL '$dbName'..." -ForegroundColor Yellow
    try {
        $env:PGPASSWORD = $dbPass
        # Executa o dropdb forcando o encerramento de conexoes ativas (-f) e com a ordem de argumentos correta
        & $dropdbPath -f -h $dbHost -p $dbPort -U $dbUser --if-exists $dbName
        Write-Host "[OK] Banco de dados '$dbName' removido por completo!" -ForegroundColor Green
    } catch {
        if (-not $prismaResetSuccess) {
            Write-Warning "Falha na remocao automatica do banco: $_"
            Write-Warning "Caso necessario, apague o banco manualmente no seu pgAdmin."
        } else {
            Write-Host "[Info] O banco de dados nao pode ser excluido fisicamente (talvez por conexoes abertas), mas todas as tabelas e dados das instancias ja foram apagados com sucesso pelo Prisma!" -ForegroundColor Gray
        }
    } finally {
        $env:PGPASSWORD = $null
    }
}

# 4. Remover arquivos gerados (.env, node_modules e migrations do Prisma)
Write-Host ""
Write-Host "Removendo arquivos temporarios e dependencias..." -ForegroundColor Yellow

$nodeModulesPath = Join-Path $PSScriptRoot "node_modules"
if (Test-Path $nodeModulesPath) {
    Write-Host "Removendo pasta node_modules (isso pode levar alguns segundos)..." -ForegroundColor Gray
    Remove-Item -Path $nodeModulesPath -Recurse -Force -ErrorAction SilentlyContinue
}

$migrationsPath = Join-Path $PSScriptRoot "prisma\migrations"
if (Test-Path $migrationsPath) {
    Write-Host "Removendo migrations temporarias do Prisma..." -ForegroundColor Gray
    Remove-Item -Path $migrationsPath -Recurse -Force -ErrorAction SilentlyContinue
}

$instancesPath = Join-Path $PSScriptRoot "instances"
if (Test-Path $instancesPath) {
    Write-Host "Removendo arquivos de conexao das instancias locais..." -ForegroundColor Gray
    Get-ChildItem -Path $instancesPath -Recurse -Exclude ".gitkeep" | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "=========================================================" -ForegroundColor Green
Write-Host "Desinstalacao Concluida! O ambiente esta limpo de novo." -ForegroundColor Green
Write-Host "=========================================================" -ForegroundColor Green
