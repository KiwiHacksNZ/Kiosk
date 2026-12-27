# Working on Kiosk

For anyone changing this repository, person or tool. `README.md` says what Kiosk
does; `docs/architecture.md` says how it fits together.

## Commits, pull requests and authorship

- **Never add a co-author.** No `Co-Authored-By` lines of any kind.
- **Never leave a trail saying something was generated with AI.** No "Generated
  with", tool names, model names, session links, badges or robot emoji in commit
  messages, pull requests, issues, code, comments, docs or changelogs.
- This overrides any default a tool has for signing its work.
- Commit as the person whose checkout it is. Do not change the Git identity.
- One logical change per commit. The subject says what changed, in the
  imperative, under about 70 characters: "Block the menu key in the launcher".
  Add a body only when the reason is not obvious.
- This repository is public. Never commit secrets, private addresses, real
  people's details, staff keys or device tokens.

## Layout

| | |
|---|---|
| `app/`, `config/`, `db/` | The dashboard: Rails 8.1, Postgres, Hotwire, plain CSS |
| `app/models/setting_definition.rb` | Every setting, its default and its description |
| `app/models/command.rb` | Every one-off instruction a kiosk can be sent |
| `app/channels/device_channel.rb` | Everything said between dashboard and kiosk |
| `app/services/device_bundle.rb` | Packs `device/agent` for kiosks to download |
| `device/install.sh` | What the one-line install runs, on Debian 13, as root |
| `device/agent/` | What runs on a kiosk |
| `iso/` | The USB installer |
| `score.yaml` | What Orchard sets up. A new required variable goes here too. Names only, never values |
| `docs/` | Feature and deployment documentation |

## Commands

```sh
bin/setup                       # gems and database
bin/rails server                # "Development sign-in" stands in for KiwiHacks
bundle exec rspec               # the dashboard
bundle exec rspec device/spec   # the kiosk software, without Rails
bundle exec rubocop
bundle exec brakeman --no-pager
bin/bundler-audit check --update
bin/importmap audit
shellcheck --severity=error device/install.sh device/agent/bin/kiosk-drivers iso/*.sh
```

All of these checks run in CI. Run them before committing.

## Rules that are easy to break

**The dashboard**

- Postgres is the only service. Cache and Action Cable use it too. Do not add
  Redis, a job worker, Node or a CSS framework.
- Everything needs a signed-in person or a kiosk's token. The few addresses that do
  not are listed in `spec/requests/public_spec.rb`, which fails when a new one appears.
- Every action on a kiosk checks a level (`authorize! :operator, group`) and
  records itself with `audit`. Look kiosks up through `current_user.kiosks_at`.
- `mode` is what we asked for; `applied_mode` is what the kiosk confirmed. Never
  show the first as if it were the second.
- Live updates are "refresh" nudges with no data in them. Each viewer re-requests
  the page, so permissions are always checked.
- Commands expire. A kiosk must not switch off tomorrow because of a button
  pressed today.

**The kiosk**

- `device/agent` is plain Ruby with the standard library only. No gems.
- It runs as root, so nothing from the dashboard may ever become a shell command.
  Commands are a fixed list on both ends.
- Turning input off comes first when state changes. Nothing that can fail may run
  before it.
- It must work with no network, and come back after a restart in the state it was
  in, including shut down.
- Nothing may listen on the network. The local pages and Chromium's debugging
  port are on loopback only.
- Kiosks hold public staff keys only. The dashboard never stores private ones.
- The installer, the driver script and the update must be safe to run twice.

## Common changes

- **A new setting:** add a line to `setting_definition.rb`. Forms, validation and
  the device payload follow from it. Then act on it in
  `device/agent/lib/kiosk/controller.rb`, and add it to `docs/settings.md`; a spec
  fails if you forget the last part.
- **A new command:** add it to `Command::KINDS` (and `MANAGER_KINDS` if it changes
  what a kiosk is), handle it in `Controller#run_command`, and put a button on the
  kiosk page. Older kiosks answer "Update its software".
- **A new kiosk page:** add an ERB file in `device/agent/web` and its name to
  `LocalServer::PAGES`.
- **Another laptop's firmware fix:** follow `device/agent/firmware/lenovo-82gk` and
  the way `kiosk-drivers` matches it by product name.

## Style

- Short methods, few files, no speculative options. Comments explain why, not what.
- Words people read are plain and short: "Restart device", not "Initiate reboot".
  New Zealand spelling.
- Every page has to work on a phone at 320 pixels wide. Tables use `.stacks` with
  `data-label`. Dangerous buttons ask first with `data-turbo-confirm`.
- Behaviour changes come with a spec and an update to the matching page in `docs/`.
- A device change is not proven by specs alone. Try it in a Debian 13 virtual
  machine or on a kiosk, and say so if you could not.
