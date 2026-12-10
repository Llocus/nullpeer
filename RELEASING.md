# Releasing

Every push to `main` goes through [`.github/workflows/release.yml`](.github/workflows/release.yml):

1. **Test.** `flutter analyze` and `flutter test`. Pushes to `dev` and pull requests stop here, so work can pile up on `dev` and ship together when it is merged into `main`.
2. **Plan.** `dart run tool/release.dart plan` compares `HEAD` with the last release tag and asks the update server what is already out. It picks one of three modes:

   | Mode | When | What users get |
   |---|---|---|
   | `none` | Only docs, tests, `tool/` or `.github/` changed | Nothing |
   | `patch` | Only `.dart` files under `lib/` changed since the last full release, with the same version and Flutter | Android and Linux download just the new compiled code. Windows, macOS and Web get a full update, since they cannot take a code push |
   | `full` | Anything else: `pubspec.yaml`, `pubspec.lock`, assets, translations, native code, a new version in `pubspec.yaml` or a new Flutter | A new APK, Linux bundle, Windows installer, macOS app and web build |

3. **Build.** Android, Linux, Windows, macOS and Web are built in parallel. Build numbers count up on their own; only the version in `pubspec.yaml` is set by hand.
4. **Publish.** Every file is signed with the release key and uploaded to the update service. It shows up on the downloads page, and installed apps offer it on their next check. A `release/<version>+<build>` tag marks what shipped. Full releases also get a GitHub release with the files and their SHA-256 sums.

To force a full release, run the workflow by hand from the Actions tab and tick **full**.

If a release fails only because a job never got a machine (GitHub sometimes runs out of macOS runners), [`.github/workflows/retry.yml`](.github/workflows/retry.yml) waits and reruns the failed jobs, up to three times, with 5, 10 and 15 minutes between tries. A job that fails in its own steps is never retried: that needs a fix.

## Setup

Repository **variables**:

| Name | Value |
|---|---|
| `SERVER_URL` | `https://nullpeer.com` |
| `DEPLOY_HOST` | The server's address |
| `RELEASE_PUBLIC_KEY` | The release public key built into the apps |

Secrets in the **`production`** environment:

| Name | Value |
|---|---|
| `RELEASE_SIGNING_KEY` | The Ed25519 release signing key (PEM) |
| `UPDATE_ADMIN_TOKEN` | The update service admin token |
| `DEPLOY_SSH_KEY` | A private key for the server's `deploy` user, which may only open a tunnel to the update service |
| `DEPLOY_KNOWN_HOSTS` | The server's SSH host key line |
| `ANDROID_KEYSTORE_BASE64` | The Android keystore, base64 encoded. It must be the same keystore used for earlier releases, or Android refuses the update |
| `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | The keystore's details |

On the server, the `deploy` user's `~/.ssh/authorized_keys` holds the public half of `DEPLOY_SSH_KEY`, limited to the tunnel:

```
restrict,port-forwarding,permitopen="127.0.0.1:8080" ssh-ed25519 AAAA... github-actions
```
