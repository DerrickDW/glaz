# The AI agent: any provider

The glasses' **Assistant** and **Factchecker** send your question to an AI
agent and show the answer on the lens. The phone does the talking: it
turns your voice into text, asks the agent over the network, and passes
the answer to the glasses. Pick the agent in monkey-glaz, **More > Services > AI
agent**, from these providers:

| Provider | Server | Model it starts with | Key |
| --- | --- | --- | --- |
| Self-hosted (Hermes, Ollama, LM Studio) | yours: below | `hermes-agent` | the server's, if it wants one |
| OpenAI | `https://api.openai.com/v1` | `gpt-4o-mini` | [platform.openai.com](https://platform.openai.com/api-keys) |
| OpenRouter | `https://openrouter.ai/api/v1` | `openai/gpt-4o-mini` | [openrouter.ai/keys](https://openrouter.ai/keys) |
| Google Gemini | `https://generativelanguage.googleapis.com/v1beta/openai` | `gemini-helium` | [aistudio.google.com](https://aistudio.google.com/apikey) |
| Anthropic | `https://api.anthropic.com` | `claude-sonnet-4-5` | [console.anthropic.com](https://console.anthropic.com/settings/keys) |
| Custom | any server with the OpenAI chat API | yours | if it wants one |

A preset fills the server and the model: leave those fields empty to use
its own, or type others (another model, a proxy). monkey-glaz keeps the server,
key and model of each provider apart, so switching back and forth keeps
them, and one provider's key is never sent to another. All but Anthropic
speak OpenAI's chat completions API -- Gemini through Google's
[OpenAI-compatible endpoint](https://ai.google.dev/gemini-api/docs/openai);
Anthropic gets its own [Messages API](https://docs.anthropic.com/en/api/messages)
(`x-api-key`, photos as base64 image blocks). Everything here stays on the
phone; none of it goes to the glasses.

The Server field takes the host alone (`/v1` is added), an API's base
path (`https://openrouter.ai/api/v1`, Gemini's `.../v1beta/openai`), or
the whole endpoint (`.../v1/chat/completions`).

Pick a model that takes images if you want the Assistant to see the
glasses' photos (`@photo`, below).

## Plain HTTP: your network and tailnet only

monkey-glaz sends plain `http://` only to the phone itself, private addresses
(`10.x`, `172.16-31.x`, `192.168.x`), link-local ones, Tailscale's
`100.64.0.0/10` and `*.ts.net` names, names ending in `.local`, `.lan`,
`.home.arpa` or `.internal`, and names without a dot. Anything on the
Internet takes `https://` (the glasses' own apps that use the Internet
hold to this too). So a local server works as it is:

- **Ollama**: `OLLAMA_HOST=0.0.0.0 ollama serve` on the computer, then
  Server `http://192.168.1.20:11434`, Model the one you pulled
  (`llama3.2-vision`, say), no key.
- **LM Studio**: its server on, "Serve on Local Network", then Server
  `http://192.168.1.20:1234`.

## Self-hosted: Hermes Agent over Tailscale

The rest of this page sets up the self-hosted provider with
[Hermes Agent](https://hermes-agent.nousresearch.com), running on a
computer of yours, and [Tailscale](https://tailscale.com) to let the phone
reach that computer from anywhere.

You need:

- Hermes Agent installed on a computer that stays on (a home server, a
  desktop, a VPS);
- Tailscale on that computer and on the phone, both signed in to the same
  tailnet;
- monkey-glaz on the phone, and the Assistant app on the glasses.

### 1. Turn on Hermes' API server

Hermes has an OpenAI-compatible API server, off by default
([Hermes docs: API server](https://hermes-agent.nousresearch.com/docs/user-guide/features/api-server)).
Add to `~/.hermes/.env` on the computer:

```sh
API_SERVER_ENABLED=true
API_SERVER_KEY=<a long random string>   # e.g. from: openssl rand -hex 32
# API_SERVER_PORT=8642                  # the default
# API_SERVER_HOST=127.0.0.1             # the default: this computer only
```

Start it:

```sh
hermes gateway
# [API Server] API server listening on http://127.0.0.1:8642
```

Check it on the computer itself:

```sh
curl http://127.0.0.1:8642/v1/chat/completions \
  -H "Authorization: Bearer $API_SERVER_KEY" \
  -H 'Content-Type: application/json' \
  -d '{"model":"hermes-agent","messages":[{"role":"user","content":"What is 137 + 1?"}]}'
```

### 2. Let the phone reach it

Pick one. **Option A** suits almost everyone.

#### Option A: `tailscale serve` (recommended)

Tailscale publishes the port on your tailnet as HTTPS, with a real
certificate, and Hermes keeps listening on `127.0.0.1` only. Nothing
outside your tailnet can reach it.

In the [Tailscale admin console](https://login.tailscale.com/admin/dns),
turn on **MagicDNS** and **HTTPS certificates** once. Then, on the computer:

```sh
tailscale serve --bg 8642
```

It prints the address, something like `https://hermes.tail1234.ts.net`.
`--bg` keeps it on across reboots; `tailscale serve status` shows it, and
`tailscale serve reset` turns it off.
([Tailscale docs: serve](https://tailscale.com/kb/1242/tailscale-serve))

**Server** in monkey-glaz: `https://hermes.tail1234.ts.net`

#### Option B: plain HTTP on the tailnet

No HTTPS certificates needed: Hermes listens on the computer's Tailscale
address and the phone connects to port 8642 directly. The traffic is still
encrypted, by Tailscale's WireGuard tunnel. The MagicDNS name or the
`100.x.y.z` address both work.

In `~/.hermes/.env`:

```sh
API_SERVER_HOST=100.x.y.z   # this computer's address: tailscale ip -4
```

Restart `hermes gateway`. Binding to the Tailscale address keeps Hermes
off your local network; `0.0.0.0` would open it there too. If Hermes starts
before Tailscale is up, it cannot bind to that address: start it after
Tailscale (with systemd, `After=tailscaled.service`). A firewall on the
computer has to let port 8642 in on the `tailscale0` interface.

**Server** in monkey-glaz: `http://hermes.tail1234.ts.net:8642`

#### Option C: `tailscale funnel` (phone without Tailscale)

Funnel puts the server **on the public internet**, so the phone needs no
Tailscale app. The API key is then the only thing keeping strangers out:
make it long and random, and prefer Options A or B if you can.

```sh
tailscale funnel --bg 8642
```

Funnel has to be allowed for the computer in the tailnet's access policy
the first time; the command says how.
([Tailscale docs: funnel](https://tailscale.com/kb/1311/tailscale-funnel))

**Server** in monkey-glaz: `https://hermes.tail1234.ts.net`

#### Option D: your home network

Without Tailscale, at home only: `API_SERVER_HOST=0.0.0.0` (or the
computer's LAN address), and **Server** `http://192.168.1.137:8642`.
The key and the questions then cross your home network unencrypted, and
anyone on it can reach Hermes: prefer Options A or B away from a network
you trust.

### 3. Set up monkey-glaz

On the phone, open **More > Services** and tap **AI agent** (its switch
is on by default). Its page has:

| Field | Value |
| --- | --- |
| Provider | Self-hosted (Hermes, Ollama, LM Studio) |
| Server | the address from step 2; with or without `/v1` at the end |
| Key | `API_SERVER_KEY` from `~/.hermes/.env` |
| Model | `hermes-agent` |

Both Assistant and Factchecker ask this agent, and have no switches of their
own: switching AI agent off stops both. Their pages in the Menu tab show
it in a row, **AI agent**, which opens this same page. Under the settings
it lists the requests, the newest 50: which app asked, when, how long the
answer took, and its start or what went wrong -- the first place to look
when the glasses wait in vain. On
**Menu > Assistant**, pick the language you will ask in, and whether
answers are read aloud (headphones only).

Then on the glasses: **Apps > Assistant**, tap, ask, tap again.

## What the agent can do on the glasses

Hermes runs its own tools on its own computer; hosted models answer from
what they know. monkey-glaz adds what only the
phone and the glasses can do, as commands the agent writes in its answer:
open an app on the glasses, change an app's setting, take a photo with the
glasses, look through the photos and recordings and their transcripts. monkey-glaz
explains these to the agent in the system prompt with every question;
nothing needs setting up in Hermes or the provider. **Menu > Assistant > Photos and
recordings** turns the photo and recording access off. The details are in
[PROTOCOL.md, "Assistant"](PROTOCOL.md#assistant).

## When it does not work

The Assistant shows what went wrong on the glasses, and **More > Log**
(Assistant) on the phone has the whole story.

| On the glasses | Check |
| --- | --- |
| `cannot reach the agent` | The phone is online; for a server of your own, Tailscale is on on the phone, `hermes gateway` (or Ollama) is running, the Server address is right. Open the Server address in the phone's browser: any page, even an error, means it is reachable; a timeout means it is not. |
| `the agent refused the key (401)` | Key in monkey-glaz is the provider's key, or `API_SERVER_KEY` exactly, no spaces. |
| `the server sends elsewhere (301)` | An `http://` address for an HTTPS server, or the other way round: use the address the message names. |
| `agent error 404` | Server points at the wrong place: the host and port only, the API's base path, or ending in `/v1`; with a hosted provider, often a model name it does not know (the rest of the message says). Gemini: new keys cannot ask retired models (`gemini-2.5-flash`, `gemini-2.0-flash`); empty the Model field for the preset's, or pick one from [Google's list](https://ai.google.dev/gemini-api/docs/models). |
| `agent error 400: Please pass a valid API key` | Gemini's answer to a wrong or missing key: the key from [aistudio.google.com](https://aistudio.google.com/apikey), whole. |
| `agent error 429` | The provider's rate limit or credit ran out. |
| `no answer in 120 s` | The agent took too long (Hermes running tools, a big local model); try a simpler question, or check Hermes' own log. |
| `plain http:// only on your network or tailnet` | Plain `http://` to an address on the Internet: use `https://`, or the server's LAN or tailnet address. |
