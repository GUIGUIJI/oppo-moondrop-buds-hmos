# 我的耳机 (My Earbuds for HarmonyOS)

> 一款高颜值、多品牌蓝牙耳机控制 App（HarmonyOS / ArkTS），支持 OPPO Enco / 一加及水月雨（Moondrop）耳机。

![HarmonyOS](https://img.shields.io/badge/HarmonyOS-5.0%2B-blue)
![ArkTS](https://img.shields.io/badge/Language-ArkTS-green)
![License](https://img.shields.io/badge/License-MIT-yellow)

---

## 📖 项目简介

「我的耳机」是一款面向 HarmonyOS 的第三方蓝牙耳机管理工具。采用毛玻璃卡片式设计与自定义背景，将多款常用耳机集中管理，提供电量显示、降噪模式切换、音效调节与游戏模式等快捷控制。

> 本项目为非官方第三方应用，与 OPPO、一加、水月雨等品牌无任何关联。

---

## 📱 界面预览

| 设备总览 | 耳机控制 |
| :---: | :---: |
| ![设备总览](docs/screenshots/home.jpg) | ![耳机控制](docs/screenshots/control.jpg) |

---

## ✨ 核心功能

- **多设备卡片管理**：常用耳机卡片化展示，点击进入控制，长按新增/移除卡片。
- **连接状态与电量**：实时显示左耳（L）、右耳（R）及充电盒电量与连接状态。
- **降噪控制**：支持关闭 / 降噪 / 通透模式切换，支持降噪档位选择。
- **音效与游戏模式**：支持 Enco Master 调音读取与低延迟游戏模式开关。
- **查找设备**：一键查找并连接附近蓝牙耳机。
- **个性化外观**：自定义背景壁纸与产品图，搭配半透明毛玻璃卡片 UI。

---

## 🎧 支持设备

- **OPPO / 一加**
  - OPPO Enco Air4 Pro
  - OPPO Enco X
  - OnePlus Buds
- **水月雨 (Moondrop)**
  - 水月雨 PILL

---

## 🛠️ 技术栈与结构

- **平台**：HarmonyOS (API [填写版本])
- **语言**：ArkTS / ArkUI
- **通信**：Bluetooth BLE / GATT（含 GAIA over BLE）
- **UI**：自定义毛玻璃卡片、动态背景、底部双栏导航

```text
entry/src/main/ets/
├── pages/          # 页面（设备列表、设备详情）
├── components/     # 毛玻璃卡片等 UI 组件
├── protocol/       # 蓝牙连接与协议控制层
├── model/          # 设备数据模型
└── utils/          # 工具类