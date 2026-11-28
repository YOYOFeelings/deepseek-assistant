# 贡献指南 / Contributing

> 本项目已转为**社区维护**。原作者只维护 `ApiConfig` 里的接口路径，功能、界面、适配都由社区推进。

感谢你愿意花时间。以下内容尽量短，只讲真正会影响合并的部分。

---

## 可以贡献什么

- 适配 DeepSeek 前端改版后的新页面、新接口字段
- 修复崩溃、布局错位、深色模式对比度问题
- 新增只读类功能（例如用量导出、账单筛选）
- 完善文档、补充截图、修正错别字

## 不建议提交什么

- 自动过人机验证、批量注册、薅额度一类的能力
- 把数据上传到自有服务器的「云同步」功能
- 引入体积巨大的依赖，只为一个小动画
- 删除文件头版权声明或改动许可证

---

## 本地构建

```bash
git clone https://github.com/YOYOFeelings/deepseek-assistant.git
cd deepseek-assistant/deepseek_app
flutter pub get
flutter build apk --release
```

要求 Flutter 3.35+、Android SDK、JDK 17+。产物在 `build/app/outputs/flutter-apk/app-release.apk`。

调试阶段建议直接 `flutter run`，登录用「手动粘贴凭证」更快，省去每次走网页流程。

---

## 改接口的正确姿势

所有请求路径、请求头、超时都集中在 **`lib/api/deepseek_api.dart` 顶部的 `ApiConfig`**。官方改版时：

1. 打开 platform.deepseek.com，F12 看 Network，找到对应请求的真实路径；
2. 只改 `ApiConfig` 里的常量，或 `_send()` 里的响应拆包逻辑；
3. 页面层不要出现 URL 字符串。

字段映射在各 `fetchXxx()` 方法里，尽量用容错写法（`_pickText`、`_asInt`），缺字段时退化为空值而不是抛异常。

---

## 代码约定

- 每个源文件保留开头四行 SPDX 版权声明，这是 AGPL-3.0 的要求，不是装饰。
- `flutter analyze` 必须 0 error。`info` 级别的 `prefer_const` 尽量顺手修掉。
- 颜色只从 `lib/core/app_colors.dart` 取，不要在页面里写死 `Colors.grey`。
- 新增文案用简体中文，简洁直白，不要写营销腔。
- 提交信息用 `feat: / fix: / docs: / refactor:` 前缀，一句话说清改了什么。

---

## 提 PR

1. Fork，从 `main` 切分支：`fix/usage-chart-empty`
2. 一个 PR 只做一件事，改动尽量小
3. 描述里写清：现象、原因、改法，最好附截图
4. 涉及界面改动的，附上亮色与深色两张图

合并后你的 GitHub 账号会自动出现在 App 的「关于 → 贡献者」列表里——那个列表直接读仓库的 contributors 接口，不需要手动登记。

---

## 行为准则

就事论事。可以对代码苛刻，不要对人苛刻。

---

# Contributing (English)

This project is **community-maintained**. The original author only maintains the endpoint paths inside `ApiConfig`; features, UI and compatibility are driven by the community.

## Welcome

- Adapting to DeepSeek frontend changes (new pages, new response fields)
- Fixing crashes, layout issues, dark-mode contrast problems
- Read-only features such as usage export or billing filters
- Documentation, screenshots, typo fixes

## Not welcome

- CAPTCHA bypass, bulk registration or credit abuse
- "Cloud sync" that uploads account data to a third-party server
- Heavy dependencies for a single animation
- Removing copyright headers or changing the license

## Build locally

```bash
git clone https://github.com/YOYOFeelings/deepseek-assistant.git
cd deepseek-assistant/deepseek_app
flutter pub get
flutter build apk --release
```

Requires Flutter 3.35+, Android SDK and JDK 17+. The APK lands in `build/app/outputs/flutter-apk/app-release.apk`.

## Changing endpoints

Every URL, header and timeout lives in `ApiConfig` at the top of `lib/api/deepseek_api.dart`. When the official site changes, inspect the real request in DevTools and update that class only — never hardcode URLs in pages. Keep field parsing tolerant so a missing field degrades to an empty value instead of throwing.

## Conventions

- Keep the four-line SPDX header in every source file — it is an AGPL-3.0 requirement.
- `flutter analyze` must report 0 errors.
- Take colors from `lib/core/app_colors.dart` only.
- Commit messages use `feat: / fix: / docs: / refactor:` prefixes.

## Pull requests

One PR, one change. Describe the symptom, the cause and the fix, and attach light/dark screenshots for UI work. After merging, your GitHub account shows up automatically in the app's **About → Contributors** list, which reads the repository's contributors endpoint.
