# Network

Buttons for fixing and checking your network connection.

| File | What it does |
|---|---|
| `fix_network.bat` | Clears the DNS cache, gets a new IP address, then tests the internet and DNS. Getting a new IP address needs administrator rights, so it asks for them (a Windows prompt). If you say no, it skips that step and still does the rest. Your connection drops for a few seconds while the IP address is renewed. |
| `fix_wifi.bat` | Checks the Wi-Fi adapter: whether it's found and enabled, the Wi-Fi switch, the Wi-Fi service, the connection, the IP address, the router and the internet. It also counts Wi-Fi errors from the last 7 days. If something is wrong, it asks whether to repair it, which needs administrator rights (a Windows prompt). The repair tries these steps one at a time and stops as soon as Wi-Fi works again: turn the Wi-Fi switch on, restart the Wi-Fi service, turn the adapter off and on, restart the Wi-Fi driver, then scan for hardware changes. Run it when Wi-Fi stops working, instead of restarting the computer. |
| `network_info.bat` | Shows a short summary of each active connection: network name, IP address, gateway, DNS servers, MAC address and speed. It also shows your public IP address. The connection used for the internet is marked in green. |
| `wifi_passwords.bat` | Lists every Wi-Fi network saved on this computer, with its password. Company networks (such as eduroam) don't have a shared password, so none is shown for them. |

## Notes

- `wifi_passwords.bat` shows passwords on screen, so be careful when someone can see your screen. It doesn't save them anywhere.
- `network_info.bat` asks api.ipify.org for your public IP address. If there's no internet, it shows "unknown".
- During a `fix_wifi.bat` repair, Wi-Fi (and a VPN, if you use one) disconnects for a moment. Each step waits up to 45 seconds for Wi-Fi to come back.
- If `fix_wifi.bat` can't fix it, restart the computer. If the Wi-Fi keeps crashing, update the Wi-Fi driver using your PC maker's support app (such as HP Support Assistant) or Settings > Windows Update > Advanced options > Optional updates.
- If `fix_network.bat` reports problems, try restarting your router or the computer.
