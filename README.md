# JLUCloud

JLUCloud 是面向吉林大学学生的第三方 Android 应用。它通过吉大教务系统同步课表、成绩和考试安排，也可以浏览校内通知。同步后的数据保存在设备本地，方便离线查看。

## 下载和安装

[JLUCloud 下载页](https://jlucloud-releases.pages.dev/)提供 APK。应用支持 Android 7.0 及以上，已安装用户可以在应用内检查更新。

| 安装包 | 适用设备 |
| --- | --- |
| `arm64-v8a` | 大多数 Android 手机 |
| `armeabi-v7a` | 仅支持 32 位 ARM 的旧设备 |
| `x86_64` | 使用 x86_64 Android 镜像的模拟器 |

## 功能

- **课表**支持按周和学期查看、查看课程详情、设置课程颜色，以及保存或分享周课表海报。
- **成绩与考试**支持查看各学期成绩、绩点、学分与考试安排，并提供成绩计算入口。
- **校内通知**可以浏览通知列表、查看正文和下载附件。
- **通知提醒**支持上课、考试、明日课程、数据刷新和版本更新，可分别开启。准时提醒受设备权限和系统设置影响。

## 界面截图

| 首页 | 成绩 | 考试安排 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/home.png" alt="应用首页" width="230"> | <img src="docs/screenshots/grades-approved.png" alt="2024–2025 学年第一学期成绩" width="230"> | <img src="docs/screenshots/exams-2024-2025-1.png" alt="2024–2025 学年第一学期考试安排" width="230"> |

| 周课表列表 | 周课表网格 | 学期课表 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/schedule-week-12.png" alt="2025–2026 学年第一学期第 12 周课表列表" width="230"> | <img src="docs/screenshots/schedule-grid-12.png" alt="2025–2026 学年第一学期第 12 周课表网格" width="230"> | <img src="docs/screenshots/schedule-semester.png" alt="2025–2026 学年第一学期课表" width="230"> |

| 选课算均分 | 目标反推 | 通知提醒 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/grade-calculator.png" alt="选课算均分" width="230"> | <img src="docs/screenshots/goal-calculator.png" alt="目标均分反推" width="230"> | <img src="docs/screenshots/reminders.png" alt="通知提醒设置" width="230"> |

## 本地运行

准备 Flutter SDK（项目使用 Flutter 3.47.2、Dart 3.13.2）、JDK 17 或 21 和 Android SDK，并连接 Android 设备或启动模拟器。

```sh
flutter pub get
flutter devices
flutter run
flutter test
```

源码版本为 `1.0.68+72`。正式 APK 使用独立签名配置，从源码调试时由 Android 工具链使用调试签名。

## 数据存储

教务登录在应用内嵌的学校网页完成。教务缓存和登录会话存储在设备本地，应用会访问学校服务及发布地址以同步数据和检查更新。
