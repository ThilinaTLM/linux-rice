<div align="center">

# 🍚 linux-rice

**My personal Linux setup — configs, add-ons and small tools that make the desktop feel just right.**

![Arch Linux](https://img.shields.io/badge/Arch_Linux-1793D1?style=for-the-badge&logo=archlinux&logoColor=white)
![KDE Plasma](https://img.shields.io/badge/KDE_Plasma_6-1D99F3?style=for-the-badge&logo=kde&logoColor=white)
![License](https://img.shields.io/badge/License-Apache_2.0-D22128?style=for-the-badge&logo=apache&logoColor=white)

</div>

---

## ✨ What's inside

| Project | Description |
| --- | --- |
| [`vn130-plasma-widget`](./vn130-plasma-widget) | KDE Plasma 6 tray widget that resets Bluetooth and reliably connects a paired headset (VN130 by default). |
| [`.nerve/skills/aur-review`](./.nerve/skills/aur-review) | Agent skill for reviewing AUR packages and PKGBUILD changes for suspicious content before upgrading. |

More configs and tools will land here as the rice evolves.

## 🚀 Getting started

```bash
git clone git@github.com:ThilinaTLM/linux-rice.git
cd linux-rice
```

Each project is self-contained — check its own README for install instructions. For example:

```bash
cd vn130-plasma-widget
./install.sh
```

## 🗂️ Layout

```
linux-rice/
├── vn130-plasma-widget/   # Plasma 6 Bluetooth headset widget
├── .nerve/skills/         # Reusable AI agent skills
├── LICENSE
└── README.md
```

## ⚠️ Disclaimer

These are personal configurations tuned for my own machine. Read scripts before running them and adapt paths, device addresses and settings to your system.

## 📄 License

Licensed under the [Apache License 2.0](./LICENSE).
