# LumaBadger support

LumaBadger Player requires a fresh installation. Pair with
[LumaBadger Server](https://github.com/LumaBadger/lumabadger-server) using a new PIN.
The player leaves OpenVideo data untouched. Download media again in the new app.

- **Can't connect** — Check that the server is running, allow Local Network
  access for discovery, or enter the server address manually. Request a new
  PIN from the server administrator if pairing has expired.
- **Can't play a file** — Try another file and check the server's media folder
  permissions and FFmpeg status. Include the file format and playback mode
  when reporting a problem.
- **Missing offline file** — Check Downloads, free space and the connected
  server. Files marked Local only can be played locally. Start a fresh
  download from Browse to associate a file with a server.

Report bugs in this project's GitHub Issues with the app and server versions,
device model, OS and steps to reproduce. Omit PINs, access tokens, private
addresses and media names. Report vulnerabilities privately using the
[security policy](../SECURITY.md).
