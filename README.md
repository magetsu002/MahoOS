<p align="center">
  <img src="docs/assets/brand/mahoos-logo-white.png" alt="MahoOS" width="240">
</p>

# MahoOS

**Linux built to recover.**

I'm building MahoOS because I want a Linux system I can use without constantly babysitting it.

It's an Arch-based system with its own desktop, update infrastructure and recovery mechanisms. The goal is to make system changes predictable, keep track of what changed and give the system a way back when something goes wrong.

Still Pre-V1. There's a lot left to do.

## Preview

<details open>
<summary><strong>Maho Lock / SDDM</strong></summary>

<br>

<p align="center">
  <a href="docs/assets/preview/maho-lock.png">
    <img src="docs/assets/preview/maho-lock.png" alt="Maho Lock and SDDM" width="100%">
  </a>
</p>

</details>

<details>
<summary><strong>Maho Dock</strong></summary>

<br>

<p align="center">
  <a href="docs/assets/preview/maho-dock.png">
    <img src="docs/assets/preview/maho-dock.png" alt="Maho Dock" width="100%">
  </a>
</p>

</details>

<details>
<summary><strong>Maho Launcher</strong></summary>

<br>

<p align="center">
  <a href="docs/assets/preview/maho-launcher.png">
    <img src="docs/assets/preview/maho-launcher.png" alt="Maho Launcher on the desktop" width="85%">
  </a>
</p>

</details>

<details>
<summary><strong>Maho Link</strong></summary>

<br>

<p align="center">
  <strong>Wi-Fi</strong>
</p>

<p align="center">
  <a href="docs/assets/preview/maho-link-wifi.png">
    <img src="docs/assets/preview/maho-link-wifi.png" alt="Maho Link Wi-Fi" width="100%">
  </a>
</p>

<p align="center">
  <strong>Bluetooth</strong>
</p>

<p align="center">
  <a href="docs/assets/preview/maho-link-bluetooth.png">
    <img src="docs/assets/preview/maho-link-bluetooth.png" alt="Maho Link Bluetooth" width="100%">
  </a>
</p>

</details>

<details>
<summary><strong>Maho Files</strong></summary>

<br>

<p align="center">
  <a href="docs/assets/preview/maho-files.png">
    <img src="docs/assets/preview/maho-files.png" alt="Maho Files" width="100%">
  </a>
</p>

</details>

<details>
<summary><strong>Maho Notify</strong></summary>

<br>

<p align="center">
  <a href="docs/assets/preview/maho-notify.png">
    <img src="docs/assets/preview/maho-notify.png" alt="Maho Notify" width="100%">
  </a>
</p>

</details>

<details>
<summary><strong>Maho Clipboard</strong></summary>

<br>

<p align="center">
  <a href="docs/assets/preview/maho-clipboard.png">
    <img src="docs/assets/preview/maho-clipboard.png" alt="Maho Clipboard on the desktop" width="70%">
  </a>
</p>

</details>

<details>
<summary><strong>More from earlier builds</strong></summary>

<br>

**Maho Edge**

<p align="center">
  <a href="docs/assets/preview/maho-edge.png">
    <img src="docs/assets/preview/maho-edge.png" alt="Maho Edge" width="58%">
  </a>
</p>

**Power &amp; Session**

<p align="center">
  <a href="docs/assets/preview/maho-power.png">
    <img src="docs/assets/preview/maho-power.png" alt="Maho Power and Session" width="100%">
  </a>
</p>

**Wallpaper Picker**

<p align="center">
  <a href="docs/assets/preview/maho-wallpaper.png">
    <img src="docs/assets/preview/maho-wallpaper.png" alt="Maho Wallpaper Picker" width="100%">
  </a>
</p>

</details>

<sub>Launcher and Clipboard are cropped desktop screenshots, with private clipboard text redacted. Dock, Link and Notify are AI-assisted edits of desktop captures. Files is an offscreen render of the actual application with sample files.</sub>

## The desktop

MahoShell is the part of the system you interact with. The dock, launcher, connectivity controls, notifications, clipboard and other desktop surfaces share a palette derived from the wallpaper.

Maho Files is a native C++/Qt file manager using KIO and GIO. It supports tabs, recursive search, Recent files, bookmarks, split browsing, file transfers, conflict handling and bulk renaming. It remembers local tabs, searches and scroll positions.

I want the desktop to feel like one system rather than a collection of separate tools.

## Underneath

The desktop is only one part of MahoOS.

MahoSystem handles updates, recovery, runtime generations and system authority. Guardian tracks system health and trust using evidence that has to remain current. Missing evidence is not treated as proof that everything is fine.

System mutations need explicit authority. Updates need a recovery path and verification. Root access alone is not enough, and destructive disk operations must never happen silently.

MahoOS still uses the existing Linux subsystems for networking, Bluetooth, audio and file operations. There's no reason to rebuild everything Linux already does well.

The actual architecture and its boundaries are documented in [Architecture](docs/ARCHITECTURE.md) and [Components](docs/COMPONENTS.md).

## Status

I'm using MahoOS as my daily driver while developing it. That doesn't mean it's ready for everyone else's machine yet.

The desktop, Guardian, updates, recovery, installer and boot-trust work are already in development. Fresh installations, hardware coverage, release verification and the remaining V1 requirements still need work.

The public tree contains the desktop refresh and recent Adaptive and Security maintenance changes, but it is not a byte-for-byte copy of every development build. The remaining V1 work is described in the [roadmap](docs/ROADMAP.md).

## Getting involved

If you want to understand how the system is put together, start with the [architecture](docs/ARCHITECTURE.md). For a specific component, the [component map](docs/COMPONENTS.md) explains where its code lives and what it owns.

You can build Maho Files and run focused tests without installing MahoOS or changing your running system. The [development guide](docs/DEVELOPMENT.md) has the commands and dependencies. Please use the [contribution guide](CONTRIBUTING.md) before changing system behavior.

For bugs and suggestions, open an [issue](https://github.com/magetsu002/MahoOS/issues). Security reports should follow [SECURITY.md](SECURITY.md).

## Documentation

[Architecture](docs/ARCHITECTURE.md) · [Components](docs/COMPONENTS.md) · [Roadmap](docs/ROADMAP.md)

[Development](docs/DEVELOPMENT.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [AGENTS.md](AGENTS.md)

## License

Original MahoOS code is licensed under GPL-3.0-only unless otherwise stated. Third-party material retains its own license.

[License](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
