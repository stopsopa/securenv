# securenv

Compact CLI tool to selectively encrypt and decrypt `.env` values using **AES-256-GCM-SIV** with **Argon2id** password-based key derivation (deterministic: the same password + variable name + value always gives the same encrypted string, versioned payloads) while preserving file comments, whitespace, and formatting.

## Installation

Download the binary for your platform from the [GitHub Releases](https://github.com/stopsopa/securenv/releases) page. Each release contains direct `curl` / `wget` commands and SHA-256 checksums for each architecture.

Once downloaded, move the binary into your system `PATH`:

```sh
# Move downloaded binary to /usr/local/bin:
sudo cp securenv /usr/local/bin/securenv

# Make it executable:
sudo chmod a+x /usr/local/bin/securenv

# Verify installation:
securenv --help

# Bring to docker

# download linux arm
curl -fL -o securenv \
  https://github.com/stopsopa/securenv/releases/download/v1.2.0/securenv-linux-arm64

chmod a+x securenv

docker run --rm \
  -v "$(pwd)/securenv:/usr/local/bin/securenv:ro" \
  --entrypoint /usr/local/bin/securenv \
  gcr.io/distroless/cc-debian13:latest \
  --help

```

## Update

The binary can replace itself with a release from GitHub (needs `curl` or `wget`, and `sha256sum` or `shasum`):

```sh
securenv --update            # update to the latest release
securenv --update v1.2.0     # install the given release (also an older one)
securenv --update --check    # only say whether there is something newer, change nothing
```

- All or nothing: the new binary is downloaded next to the installed one, its sha256 is checked against `SHA256SUMS.txt` of the release, it is executed and has to report the expected version. Only then the installed file is replaced (and restored on failure).
- The checksum comes from the same release as the binary: it protects against a broken download, not against someone who controls the release.
- `SECURENV_CONFIRM=false` skips the confirmation question (required when there is no terminal).
- `SECURENV_RELEASES=<url or local directory>` replaces the place releases come from (mirror, tests).
- If the binary lives in a directory you can't write to (e.g. `/usr/local/bin`), run it with `sudo`.
- Only releases published after this feature was added can update themselves. Older binaries have to be replaced by hand once.

## Dockerfile

Download the binary in a throwaway stage and copy only the binary into the final image:

```dockerfile
FROM debian:13-slim AS securenv

# set automatically by docker buildx / BuildKit (amd64 | arm64)
ARG TARGETARCH
ARG SECURENV_VERSION=v1.2.0

RUN apt-get update \
  && apt-get install -y --no-install-recommends curl ca-certificates \
  && rm -rf /var/lib/apt/lists/*

RUN case "${TARGETARCH}" in \
      arm64) SECURENV_ARCH="arm64" ;; \
      amd64) SECURENV_ARCH="x64" ;; \
      *) echo "unsupported TARGETARCH=>${TARGETARCH}<"; exit 1 ;; \
    esac \
  && curl -fL -o /securenv \
      "https://github.com/stopsopa/securenv/releases/download/${SECURENV_VERSION}/securenv-linux-${SECURENV_ARCH}" \
  && chmod a+x /securenv

# ---- final image ----
FROM gcr.io/distroless/cc-debian13:latest

COPY --from=securenv /securenv /usr/local/bin/securenv
```

- The linux binary is linked against glibc: use glibc based final image (debian, ubuntu, distroless `cc`). It will not run on plain alpine (musl).
- Check exact asset names and SHA-256 checksums on the [GitHub Releases](https://github.com/stopsopa/securenv/releases) page.
- Don't bake the password into the image (`ARG` / `ENV` end up in image history). Pass it at runtime and decrypt on container start:

```sh
docker run --rm -e MY_KEY="supersecretpassword" myimage \
  securenv decrypt /app/.env --password-env MY_KEY --stdout
```

## Usage

Recommended: pass the password through an environment variable.

```sh
export MY_KEY="supersecretpassword"

# Encrypt matched variables from .env.tmp into .env
securenv encrypt .env.tmp .env --mask ENCODEMASK --password-env MY_KEY

# Decrypt back to plaintext (target file is created with 0600 permissions)
securenv decrypt .env .env.tmp --mask ENCODEMASK --password-env MY_KEY
```

### Password as Argument (not recommended)

`--password` exposes the password in `ps` output and shell history. Use it only for local experiments.

```sh
securenv encrypt .env.tmp .env --mask ENCODEMASK --password "supersecretpassword"
```

### Output to Stdout

```sh
securenv encrypt .env.tmp --mask ENCODEMASK --password-env MY_KEY --stdout
```

### Custom Prefix

By default, encrypted values are prefixed with `securenv:` (e.g. `KEY="securenv:<base64>"`). You can override this using `--prefix`:

```sh
securenv encrypt .env.tmp .env --mask ENCODEMASK --password-env MY_KEY --prefix "vault:"
```

## What Exactly Is Encrypted

Everything after `=` is encrypted verbatim (quotes, inline comment, whitespace) and restored byte for byte on decrypt:

```sh
KEY='single $quoted'          # quote style restored exactly
KEY=value # inline comment    # inline comment is encrypted together with value
export KEY="value"            # `export ` stays, mask is matched against KEY
KEY="-----BEGIN PRIVATE KEY-----
multi-line quoted values are encrypted as a whole
-----END PRIVATE KEY-----"
```

- A quoted value that is never closed is an error (nothing is written).
- Each encrypted value is bound to its variable name: moving encrypted value under a different variable name makes decrypt fail. To rename a variable decrypt first, rename, encrypt again.
- Encryption is deterministic: encrypted value changes only when password, variable name or value changes (clean git diffs). Price: an observer can see *that* a value did not change between two versions of the file, and security rests fully on password strength — use a long random password.
- The mask selects what gets encrypted. A variable not matching the mask stays in plaintext — check the output after adding new secrets.

# example mask 

```sh

ENCODEMASK="/(^PUBLIC_|^FIREBASE_|^NODE_API_|^(PROJECT_NAME|NODE_ENV|JWT_EXPIRE_SECONDS|HOST|VITE_PROXY)<dollar>)/"

```

In shells and `.env` files, a literal `$` can accidentally trigger parameter expansion or variable interpolation (like `$VAR`, `$()`, or `${}`). To prevent this, securenv automatically replaces all occurrences of `<dollar>` with `$` before compiling the regex pattern. Surrounding `/.../` slashes are also stripped automatically.

## Flags & Arguments

- `encrypt <source> [target]`: Encrypt matched values from source into target.
- `decrypt <source> [target]`: Decrypt matched values from source into target.
- `--mask <VAR>`: Name of the variable (in file or process environment) containing a regex pattern. Only variables matching this regex have their values transformed. If omitted, all variables are processed.
- `--password-env <VAR>`: Name of an environment variable containing the password (recommended).
- `--password <PWD>`: Password string for encryption/decryption key derivation (AES-256-GCM via Argon2id). Visible in `ps` and shell history.
- `--prefix <PREFIX>`: Prefix marker for encrypted values (default: `securenv:`).
- `--stdout`: Output transformed content to stdout instead of target file. Target argument must not be supplied when using this flag.
- `--help`: Print compact usage information and exit.

## `##` Comment Encryption

Lines starting with `##` (optionally preceded by spaces/tabs) that contain non-whitespace content are encrypted and decrypted alongside matched env vars. The `##` marker and any whitespace before the payload stay in plaintext; only the payload is encrypted.

```sh
## this comment will be encrypted
##this too (no space)
##  and this (two spaces)
  ## leading indent preserved
### extra # treated as payload too

##         ← only whitespace after ## → left untouched
# regular single-hash comment   → always left untouched
```

Encrypted form keeps the exact prefix so the file remains valid:

```sh
## securenv:<base64>
```

## dev

See [DEV.md](DEV.md) for local development setup, toolchain requirements, testing, and release process.
