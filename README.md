# WireGuard VPN — Automated Ubuntu Setup

Let's keep it simple, it's a Bash script to install and configure a self-hosted WireGuard VPN on Ubuntu 24.04 LTS and above, so you don't have to move a figure, maybe some figures still, but you know what I mean

## 1. Installation

Download `setup-wireguard.sh`, then run:

```bash
cd ~/Downloads
chmod +x setup-wireguard.sh
sudo SHOW_SECRETS=1 bash setup-wireguard.sh
```

### Expected output

```text
Endpoint: <YOUR_PUBLIC_IP>:51820
Network interface: enp3s0
Server address: 10.8.0.1/24
Client address: 10.8.0.2/32
Server public key:  <GENERATED_KEY>
Client public key:  <GENERATED_KEY>
Server private key: <GENERATED_KEY>
Client private key: <GENERATED_KEY>
Client config: /etc/wireguard/client1.conf
```
## 2. Router Port Forwarding (Important)

Port forwarding allows devices outside your home network to connect to your VPN server.

### Step 1 — Find your router IP address

```bash
ip route | grep default
```

The address after `default via` is your router's IP address.

### Step 2 — Find your Ubuntu server's local IP address

```bash
ip -4 route get 1.1.1.1
```

Look for the address after `src`. For example, `192.168.18.5`.

### Step 3 — Log into your router

1. Open your router's IP address in a web browser.
2. Log into the router administration page. Check the sticker on your router for default login information.
3. Find **Port Forwarding**, usually under **Advanced**, **NAT**, or **Virtual Server** settings.

If you cannot find the setting, search for your router model or ask ChatGPT using a photo of the router. Hide any passwords, QR codes and serial numbers first :).

### Step 4 — Create a port forwarding rule

| Setting | Value |
|---|---|
| Rule name | WireGuard |
| WAN port (external) | 51820–51820 |
| LAN port (internal) | 51820–51820 |
| Internal client | `192.168.18.5` (example) |
| Protocol | UDP |
| Enabled | Yes |

Replace the example internal client IP with your Ubuntu server's actual local IP address. Save and apply the rule. Reserve that IP address in your router's DHCP settings so it does not change after a reboot.

### Step 5 — Verify the Ubuntu server

```bash
sudo systemctl is-active wg-quick@wg0
sudo wg show
sudo ss -lun | grep 51820
sysctl net.ipv4.ip_forward
```

Expected results: the service is `active`, WireGuard is listening on UDP port `51820`, and `net.ipv4.ip_forward = 1`.

If the connection fails, check the router rule, firewall, public IP address and whether your ISP uses CGNAT or another upstream NAT router. CGNAT may prevent ordinary port forwarding.

## 3. Connect Your Client Device

Download the official [WireGuard application](https://www.wireguard.com/install/) for Windows, macOS, Android or iPhone.

### iPhone setup

1. Install [WireGuard from the App Store](https://apps.apple.com/app/wireguard/id1441195209).
2. Display the QR code on Ubuntu (use a fresh configuration if keys were exposed):

   ```bash
   sudo sh -c 'qrencode -t ANSIUTF8 < /etc/wireguard/client1.conf'
   ```

3. Open WireGuard and press **+**.
4. Select **Create from QR code** and scan the QR code.
5. Name the tunnel `Canada VPN` and save it.
6. Turn off Wi-Fi, switch to mobile data and activate the VPN.

For desktop clients, securely transfer and import `client1.conf` instead.

### Verify the connection

Run on Ubuntu:

```bash
sudo watch -n 1 wg show
```

Look for a recent **latest handshake** and increasing **transfer** counters. Press `Ctrl+C` to exit.

On your client, visit [https://ipinfo.io](https://ipinfo.io) and check that your public IPv4 address matches the VPN server's public IPv4 address.

## 4. Default Configuration

| Parameter | Value |
|---|---|
| VPN protocol | WireGuard |
| Interface | `wg0` |
| Port | `51820/UDP` |
| VPN subnet | `10.8.0.0/24` |
| Server VPN IP | `10.8.0.1` |
| Client VPN IP | `10.8.0.2` |
| DNS | `1.1.1.1` |
| Persistent keepalive | 25 seconds |
| IPv4 forwarding | Enabled |
| NAT | Enabled |
| Automatic startup | Enabled |
| IPv4 traffic tunneling | Enabled |

## 5. Generated Files

```text
/etc/wireguard/
├── wg0.conf
├── server_private.key
├── server_public.key
├── client1_private.key
├── client1_public.key
└── client1.conf
```

## 6. Useful Management Commands

| Operation | Command |
|---|---|
| Check VPN status | `sudo wg show` |
| Monitor connections | `sudo watch -n 1 wg show` |
| Start VPN | `sudo systemctl start wg-quick@wg0` |
| Stop VPN | `sudo systemctl stop wg-quick@wg0` |
| Restart VPN | `sudo systemctl restart wg-quick@wg0` |
| Check service | `sudo systemctl status wg-quick@wg0` |
| Check automatic startup | `sudo systemctl is-enabled wg-quick@wg0` |
| Enable automatic startup | `sudo systemctl enable wg-quick@wg0` |
| View logs | `sudo journalctl -u wg-quick@wg0` |
| Check forwarding | `sysctl net.ipv4.ip_forward` |
| View server public key | `sudo cat /etc/wireguard/server_public.key` |
| View server private key (sensitive) | `sudo cat /etc/wireguard/server_private.key` |

If automatic startup is enabled, WireGuard should start automatically after Ubuntu reboots.

## 7. Reference

The installation script was inspired by:

- [Vultr — How to Install WireGuard VPN on Ubuntu 24.04](https://docs.vultr.com/how-to-install-wireguard-vpn-on-ubuntu-24-04)

Author: Kai Zheng

contact Kaifan.zheng@mail.mcgill.ca if there any question or suggestion 

-----------------------------------------------------------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------------------------------------------------------
# WireGuard Monitor(Optional)

A lightweight web dashboard for monitoring a WireGuard VPN on Ubuntu.

## Features

- Connected device activity and last handshake
- Data usage per device (GB)
- Live upload and download speeds (Mbps)
- Automatic refresh every 5 seconds
- Saved usage statistics across reboots

## Installation

Download and extract the project, then run:

```bash
cd wireguard-monitor
sudo bash install.sh
```

Open [http://localhost:8765](http://localhost:8765) on your Ubuntu server.

The application starts automatically when Ubuntu boots.

## Device Names

Edit:

```bash
sudo nano /etc/wg-monitor/devices.json
```

Example:

```json
{
  "10.8.0.2": "iPhone",
  "10.8.0.3": "Windows PC"
}
```

Each device needs its own WireGuard configuration and VPN IP.

## Useful Commands

| Operation | Command |
|---|---|
| Check status | `systemctl status wg-monitor-collector wg-monitor-web` |
| Restart | `sudo systemctl restart wg-monitor-collector wg-monitor-web` |
| View logs | `sudo journalctl -u wg-monitor-collector -u wg-monitor-web -f` |
| Check auto-start | `systemctl is-enabled wg-monitor-collector wg-monitor-web` |

## Notes

- Requires Ubuntu, Python 3 and an existing WireGuard interface (`wg0`).
- Device activity is estimated from handshakes. Speeds show actual traffic, not maximum bandwidth.
- The dashboard is local-only and does not change your VPN configuration. For remote access, use an authorized SSH tunnel; do not expose port 8765 publicly.

