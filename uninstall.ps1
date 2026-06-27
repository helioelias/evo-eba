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
    Write-Host "Localizando utilitario dropdb do PostgreSQL..." -ForegroundColor Yellow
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
        # Executa o dropdb forcando o encerramento de conexoes ativas (-f)
        & $dropdbPath -f -h $dbHost -p $dbPort -U $dbUser $dbName --if-exists
        Write-Host "[OK] Banco de dados '$dbName' removido!" -ForegroundColor Green
    } catch {
        Write-Warning "Falha na remocao automatica do banco: $_"
        Write-Warning "Caso necessario, apague o banco manualmente no seu pgAdmin."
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
