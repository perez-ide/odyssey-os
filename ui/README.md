# Odyssey OS UI Surfaces (Qt / QML)

All Odyssey OS UI surfaces share Cutefish-inspired visual tokens (`ui/theme/Theme.qml`) and talk to the same local `odyssey-daemon` HTTP/IPC endpoint (`http://127.0.0.1:11435`).

## Surfaces

- `ui/summon-overlay/Main.qml` — Frameless rounded floating prompt bar with a *"Waking Odyssey..."* loading shimmer when `low_ram` devices load `Qwen3-1.7B` on demand.
- `ui/chat-window/Main.qml` — Standalone chat window with model-tier badge, conversation history, and inline confirmation cards for `confirm_required` actions.
- `ui/app-store/Main.qml` — APT + Flatpak app installer skeleton with natural-language AI search.

## Previewing on Ubuntu / KDE Plasma

```bash
qml6 ui/summon-overlay/Main.qml
# or on Qt 5:
qmlscene ui/summon-overlay/Main.qml
```
