# Game Server on GCP

Cost-optimized game server infrastructure on Google Cloud. Server auto-shuts down when idle and only runs (and costs) when players are active.

Supports any Docker-based game server: Minecraft, Valheim, Terraria, Factorio, etc.

## Setup

1. Create a GCP project and note the project ID
2. Enable required APIs:
   ```bash
   gcloud services enable compute.googleapis.com cloudfunctions.googleapis.com cloudbuild.googleapis.com storage.googleapis.com
   ```
3. Set your project context:
   ```bash
   gcloud config set project YOUR_PROJECT_ID
   ```
4. Copy an example config:
   ```bash
   cp examples/minecraft.tfvars terraform.tfvars
   ```
5. Edit `terraform.tfvars` with your project ID and settings
6. Set sensitive environment variables:
   ```bash
   export TF_VAR_secret_token="your-secret-token"
   export TF_VAR_dns_token="your-duckdns-token"
   ```
7. Deploy:
   ```bash
   terraform init
   terraform apply
   ```

## Usage

Start the server:
```bash
curl 'FUNCTION_URL?secret=YOUR_SECRET_TOKEN'
```

The function URL is shown in `terraform output start_server_curl`.

Server auto-shuts down after 5 minutes of no connections.

## Cost

When server is off: ~$0.70/month (6GB Hyperdisk only)
When server is on: ~$0.06/hour (c4a-standard-2)

## Game Examples

See `examples/` folder for configs:
- `minecraft.tfvars` - Minecraft Java Edition
- `valheim.tfvars` - Valheim
- `terraria.tfvars` - Terraria
- `factorio.tfvars` - Factorio

## Cleanup

```bash
terraform destroy
```
