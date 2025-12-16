# Secrets Reference

This document describes all secrets used by the Remember Everything system.
Actual values should be stored in a secure password manager (e.g., 1Password).

## DigitalOcean Spaces

| Secret | Description | Format |
|--------|-------------|--------|
| **Access Key ID** | Spaces access key | 24-character alphanumeric starting with "DO" |
| **Secret Access Key** | Spaces secret key | 43-character string |

**Where to get:** DO Console → API → Spaces Keys → Generate New Key

## Valkey Database

| Secret | Description | Format |
|--------|-------------|--------|
| **Host** | Valkey cluster hostname | Ends in `.valkey.db.ondigitalocean.com` |
| **Port** | Connection port | `25061` (default for managed Valkey) |
| **Password** | Auto-generated password | Shown in DO Console |

**Where to get:** DO Console → Databases → Your Cluster → Connection Details

## DO API Token

| Secret | Description | Scopes |
|--------|-------------|--------|
| **Token** | Personal access token | read, write (for GenAI Platform) |

**Where to get:** DO Console → API → Personal Access Tokens → Generate New Token

## Configuration Locations

### macOS App
- File: `~/Library/Application Support/RememberEverything/config.json`
- Contains: Spaces credentials, Valkey credentials

### Serverless Function
- File: `serverless/.env` (local development)
- Production: Set via `doctl serverless functions config set`

## First-Time Setup

1. Create all DO resources (see Quick Start in README)
2. Collect credentials from DO Console
3. For macOS app:
   ```bash
   mkdir -p ~/Library/Application\ Support/RememberEverything
   cp macos/Config/config.example.json ~/Library/Application\ Support/RememberEverything/config.json
   # Edit config.json with your credentials
   ```
4. For serverless function:
   ```bash
   cp serverless/.env.example serverless/.env
   # Edit .env with your credentials
   ```

## Security Notes

- Never commit actual credentials to git
- Rotate credentials periodically
- Use separate credentials for development and production
- The `.gitignore` already excludes `config.json` and `.env` files

