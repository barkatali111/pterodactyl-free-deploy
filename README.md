# Pterodactyl Free Deployment

Real Pterodactyl Panel + Wings on Oracle Cloud Always Free ARM64.

## Deploy
1. Oracle VM: 2 OCPU A1, 12 GB RAM, Ubuntu 22.04
2. Security List: TCP 22, 80, 443, 8080, 2022
3. On VM:
   sudo apt update && sudo apt install -y git
   sudo git clone <REPO_URL> /root/pterodactyl-free-deploy
   sudo PANEL_EMAIL=you@example.com TIMEZONE=Asia/Karachi \
     bash /root/pterodactyl-free-deploy/scripts/install-panel-wings.sh
4. Panel -> Create Node -> run "wings configure" on VM
5. sudo systemctl enable --now wings
6. Panel -> Create Server -> upload bot -> start
