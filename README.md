# DeepSeek 助手（非官方）

[English](README.en.md) | 简体中文

一个用 Flutter 写的 Material Design 3 安卓客户端，用来查看 DeepSeek 开放平台的**真实**账户数据：余额、用量趋势、API Key、充值记录。

> 本项目是非官方第三方客户端，与 DeepSeek 官方无隶属关系。它调用的是 platform.deepseek.com 网页端自身使用的内部接口，不是官方开放 API。请仅用于个人学习，并遵守 DeepSeek 的服务条款。

## 功能

- **概览**：可用余额大卡、充值余额 / 赠送额度 / 累计消费统计、按小时消费柱状图、按 API Key 拆分的费用曲线、余额构成饼图
- **充值**：预设金额与自定义金额互斥切换，微信扫码 / 支付宝收银台
- **API Key**：列表、创建、删除，创建时完整 Key 只显示一次
- **充值记录**：充值订单与赠送到账合并成时间线
- **我的**：账号信息、实名状态、设备管理入口、退出登录
- **双登录方式**：网页登录（自动检测凭证）+ 手机号登录（原生输入 + 人机验证弹窗）
- **本地缓存**：概览和 API Key 数据加密缓存在本地，按账号隔离，进页面先显示缓存再静默刷新
- **骨架屏**：加载时显示与真实布局完全一致的轮廓，数据到达不跳位
- **深色模式**：跟随系统

## 界面说明

| 位置 | 按钮 / 元素 | 作用 |
| --- | --- | --- |
| 概览右上角 | 刷新图标 | 重新拉取余额、用量和账号信息 |
| 概览右上角 | 圆形进度 | 正在后台刷新，缓存数据仍可正常浏览 |
| 概览余额卡 | 白色圆形箭头 | 只刷新余额 |
| 概览右下角 | 「添加」 | 进入 API Key 页创建密钥 |
| 任意长列表 | 上滑 / 下拉 | 右下角浮动按钮自动收起 / 展开 |
| API Key 页 | 「＋」 | 创建新 Key，名称输入框为描边样式，点进去标签会浮到左上角 |
| API Key 卡片 | 垃圾桶图标 | 删除该 Key，需二次确认 |
| 充值页 | 选择余额 / 自定义金额 | 两种输入方式互斥，不会同时出现 |
| 我的页 | 账号卡片 | 查看用户名、邮箱、手机号、实名详情 |

## 登录

### 网页登录

1. 选择「网页登录」，在内嵌页面里完成登录。
2. **不需要点任何按钮**，App 每 1.5 秒检测一次网页凭证，检测到就自动校验并进入首页。
3. 如果自动检测失败，可用底部「手动粘贴凭证」：在电脑浏览器登录后按 F12，执行 `JSON.parse(localStorage.userToken).value`，把结果粘贴进来。

### 手机号登录

1. 选择「手机号登录」，输入 11 位手机号。
2. 点「获取验证码」，底部弹出内嵌网页。
3. 在弹窗里完成人机验证并填写短信验证码，登录成功后弹窗自动关闭并进入首页。

> 人机验证必须由真人完成，App 不做也不会去破解验证码。

## 构建

环境要求：Flutter 3.35+、Android SDK、JDK 17+。

```bash
cd deepseek_app
flutter pub get
flutter build apk --release
```

产物在 `deepseek_app/build/app/outputs/flutter-apk/app-release.apk`。

## 接口维护

所有接口地址和网络配置集中在 **`deepseek_app/lib/api/deepseek_api.dart`** 顶部的 `ApiConfig` 类里。DeepSeek 前端改版后，通常只需要改这一个类：

```dart
class ApiConfig {
  static const String baseUrl = 'https://platform.deepseek.com';
  static const String currentUser = '/auth-api/v0/users/current';
  static const String userSummary = '/api/v0/users/get_user_summary';
  static const String usageByKeyAmount = '/api/v0/usage/by_api_key/amount';
  static const String usageByKeyCost = '/api/v0/usage/by_api_key/cost';
  // ...
}
```

请求统一走 `_send()`，它负责加请求头、判 HTTP 状态、拆 `{code,msg,data:{biz_code,biz_msg,biz_data}}` 三层外壳。业务方法只关心字段映射。

## 常见问题（FAQ）

**Q：登录后提示「登录凭证无效或已过期」？**
A：网页登录态过期了，重新登录一次即可。

**Q：提示「当前网络被风控」？**
A：DeepSeek 对高频请求有限流，等几分钟或换网络再试。不要在短时间内反复刷新。

**Q：余额和用量一直是 0？**
A：先确认账户里确实有消费记录。用量统计默认取最近 7 天，如果这 7 天没有调用，图表就是空的。

**Q：为什么有缓存，数据不是实时的？**
A：缓存只用于首屏快速展示，进入页面后会在后台静默刷新，成功后自动更新。想强制刷新就点右上角或下拉。

**Q：换了账号，缓存会串吗？**
A：不会。缓存按登录凭证尾号隔离，退出登录也会清空。

**Q：创建 API Key 后 Key 去哪了？**
A：完整 Key 只在创建成功的那一刻显示，平台只保存哈希。关闭弹窗后无法找回，只能删除重建。

**Q：能自动过人机验证吗？**
A：不能，也不打算做。验证码和滑块必须本人操作。

**Q：为什么不用官方开放 API？**
A：官方开放 API 只提供模型调用，不提供余额、账单、API Key 管理等控制台功能。本项目面向的是「查看自己账户」这个场景。

## 免责声明

- 本项目仅供学习交流，使用产生的任何后果由使用者自行承担。
- 请勿用于批量注册、薅羊毛、倒卖额度等违反平台规则的行为。
- 接口随时可能因官方改版失效，届时需要自行更新 `ApiConfig`。

## License

[MIT](LICENSE)
