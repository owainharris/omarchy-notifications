# Receive webhooks in WatchOut

A webhook turns an HTTP POST into a desktop notification. Scripts on the WatchOut computer can use the local listener immediately. For an internet service such as GitHub, WatchOut can publish that listener over HTTPS using Tailscale Funnel. Only the receiving computer needs Tailscale.

## Test on this computer

1. Open **WatchOut Settings → Webhooks** and turn on **Webhook listener**. The status shows the local address, normally `http://127.0.0.1:8787`.
2. Choose **New webhook**, give it a name and save it. Choose **Copy URL** on its row. The full address ends in `/hooks/<token>`. Treat it as a secret. With authentication set to **None**, anyone who can reach that URL can send notifications.
3. In the webhook editor, choose **Copy test command** and run it on the same computer. With the listener and webhook enabled, a successful POST returns `{"delivered":true}` and adds an entry to the drawer.
4. To map your own payload, choose **Listen for sample**, then send a representative POST within 60 seconds. A response of `{"captured":true}` means WatchOut saved that request as the sample. Select a notification field, click a captured field such as `body.title`, then save and send the request again to see the mapped notification.

## Receive deliveries from the internet

1. Funnel makes the listener public, including every enabled webhook. Disable endpoints you want to keep private and configure authentication on the others. **Header key** compares a named request header (default `X-Webhook-Key`) with your secret. **HMAC-SHA256** checks a hex digest of the exact request body bytes. For GitHub, use `X-Hub-Signature-256`, prefix `sha256=`, and enter the same secret in WatchOut and GitHub.
2. On the WatchOut computer, install Tailscale with `omarchy install service tailscale`, sign in, and check the connection with `tailscale status`. Funnel requires MagicDNS, HTTPS certificates and permission to use Funnel in the tailnet policy. A tailnet administrator can enable these if needed. [Tailscale Funnel requirements](https://tailscale.com/docs/features/tailscale-funnel)
3. In **Webhooks → Connection**, choose **Start Funnel**. If WatchOut offers a Tailscale approval link, follow it and retry. If it reports a local operator permission error, follow its terminal instructions. WatchOut reuses a suitable endpoint or looks for a free permitted HTTPS port among 10000, 8443 and 443.
4. Once public access shows **On**, use **Copy URL** again on the webhook row. Paste the full HTTPS URL, including any port and the token path, into your sender's webhook configuration. For GitHub, select JSON delivery, enter the secret and send a test delivery. Keep the receiving computer awake and connected.
5. **Stop Funnel** turns off WatchOut's public access. The local listener has its own switch. If you supply your own reverse proxy, **Advanced address** sets the base URL WatchOut copies. Configure the proxy separately to forward requests to the loopback listener.

## Request and response reference

Send `POST /hooks/<token>` with a JSON body or `application/x-www-form-urlencoded` form data. The maximum body size is 64 KiB. Mapping and filter fields can read `body`, `query` and selected headers such as `headers.x-github-event`. For example, filter on `body.branch` equal to `main` to show only main-branch builds.

| Result | What to check |
| --- | --- |
| Connection refused | Check the listener switch and the port shown in Connection. A remote sender needs the reachable HTTPS URL. |
| 200 with `filtered: true` | A webhook filter excluded the request. Compare its field path and value with a captured sample. |
| 400 or 405 | Check the body encoding and send a POST. Opening the URL in a browser sends a GET. |
| 401 | Check the header name and secret. For HMAC, sign the exact bytes you send, including any trailing newline. |
| 404 | Copy the URL again and check that the webhook is enabled. |
| 413 or 429 | Reduce the payload size or slow down deliveries. WatchOut accepts up to 20 requests per webhook per minute and also applies listener-wide limits. |
