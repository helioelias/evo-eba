# Guia de Instalação e Execução - Evolution API

Este documento detalha o passo a passo para instalar, configurar e executar a **Evolution API** em seu servidor de produção.

---

## 1. Pré-requisitos de Sistema

Antes de iniciar, certifique-se de que a máquina ou servidor possua instalado:
1. **Node.js** v20 ou superior.
2. **NPM** v10 ou superior.
3. Banco de dados compatível: **PostgreSQL** ou **MySQL**.

---

## 2. Configurando o Ambiente (`.env`)

A API utiliza o arquivo `.env` para carregar as variáveis de ambiente.

1. Localize o arquivo `.env` na raiz da pasta do projeto.
2. Abra o arquivo e altere as seguintes configurações importantes:

### 2.1. Conexão com o Banco de Dados (Linha 55)
Altere o valor de `DATABASE_CONNECTION_URI` informando o provedor, usuário, senha, endereço do host, porta e nome do banco de dados correspondentes ao seu servidor de banco:

```env
# Exemplo para PostgreSQL:
DATABASE_CONNECTION_URI="postgresql://usuario:senha@localhost:5432/nome_do_banco?schema=public"

# Exemplo para MySQL:
DATABASE_CONNECTION_URI="mysql://usuario:senha@localhost:3306/nome_do_banco"
```

### 2.2. Chave de Autenticação Global (Linha 393)
A Evolution API exige o envio de uma chave de segurança em todas as requisições HTTP (no cabeçalho `apikey`). Defina uma chave segura:
```env
AUTHENTICATION_API_KEY="SUA_CHAVE_DE_SEGURANCA_AQUI"
```

---

## 3. Instalação e Preparação

Abra o terminal ou prompt de comando na pasta raiz do projeto e execute os passos abaixo.

### Passo 3.1: Instalar dependências de produção
Para instalar somente os pacotes essenciais de execução e otimizar o espaço em disco do servidor, execute:
```bash
npm install --omit=dev
```

### Passo 3.2: Gerar Schemas e Aplicar Migrações do Banco de Dados
A API precisa carregar e estruturar as tabelas necessárias no seu banco de dados.

* **No Windows (PowerShell)**:
  ```powershell
  # Defina o provedor do banco de dados (postgresql ou mysql):
  $env:DATABASE_PROVIDER="postgresql"
  
  # Gere o cliente de conexão
  npm run db:generate
  
  # Aplique a estrutura das tabelas no banco
  npm run db:deploy:win
  ```

* **No Linux / macOS**:
  ```bash
  # Defina o provedor do banco de dados (postgresql ou mysql):
  export DATABASE_PROVIDER=postgresql
  
  # Gere o cliente de conexão
  npm run db:generate
  
  # Aplique a estrutura das tabelas no banco
  npm run db:deploy
  ```

---

## 4. Inicializando a API

Para rodar a API em modo de produção (usando a build de alta performance localizada na pasta `dist/`):

```bash
npm run start:prod
```

O console exibirá as mensagens de sucesso indicando que o servidor está rodando na porta padrão (geralmente `8080`):
```text
[PrismaRepository]  Repository:Prisma - ON
[SERVER]            HTTP - ON: 8080
```

---

## 5. Endereço e Teste Inicial

A API responderá no seguinte endereço local:
* **Evolution API**: `http://localhost:8080`

Para testar o funcionamento, envie uma requisição HTTP do tipo `GET` para a rota base com o cabeçalho de autenticação:

* **Método**: `GET`
* **URL**: `http://localhost:8080/`
* **Cabeçalhos (Headers)**:
  * `apikey`: `SUA_CHAVE_DE_SEGURANCA_AQUI` (configurada no passo 2.2).
