# 四品种活体适配（实验分支）

基于 `8d306ca` 的稳定性/周报分支继续开发，在
`muse-lite/all-breed-alive-rig` 中接入三花、布偶、暹罗、英国短毛。
橘猫的既有参数、纹理和运动算法保留原样。

## 适配方式

- 原有 `CatPoseProfile` 已覆盖五品种 × 小屋/专注双姿势的耳轴、触摸区域、尾链、爪接触点；
  本次直接复用这些独立校准数据，而非复制橘猫的局部像素范围。
- 每种非橘猫母版各自测量左右眼开口，按原画像素颜色分离虹膜、瞳孔、眼睑。生成 8 种姿势 × 两眼 × 三纹理 = 48 张小纹理；不修改任何原始 1024×1024 猫咪母版。
- 眼睛继续沿用追视、独立眨眼、局部驻留蹭手/开心眯眼的已有状态机和遮罩；同一张完整猫体纹理上叠加耳、尾的连续位移。眼睑材质从该眼自己的局部毛色插值，三花左右眼不会混用。
- 新猫咪使用姿势、品种相关的保守动作幅度。专注页比小屋克制；固定爪、尾根、保护眼鼻核心，留住耳根/尾根连续性。
- 资源缓存从「仅区分 home/study」改为完整 rig spec 身份。换品种（即使姿势不变）也取消旧异步加载、释放旧 `ImageInfo`、清除旧图，不让其他猫的眼睛/身体贴到新猫上。
- 原有减弱动画与后台暂停逻辑继续适用；不支持的精灵仍可回退到普通软网格。

## 可复现生成与验收

从 mobile 目录执行：

```bash
python tool/generate_breed_rigs.py
python tool/verify_breed_rigs.py
flutter analyze
flutter test test/cat_breed_alive_rig_test.dart test/cat_orange_alive_rig_test.dart test/orange_contour_test.dart
flutter test
```

Python 脚本需要 Pillow、numpy、scipy。生成脚本仅写 `breed_rig/` 下眼部纹理和
`cat_breed_alive_specs.dart`，原画不变。离线校验读取实际 CatPoseProfile，验证 8 套
spec、48 个纹理尺寸、遮罩坐标、爪/尾根固定、耳尾位移以及极端邻接网格应变。
本轮离线验收 8/8、48/48 通过，最大归一化邻点局部应变 0.592，小于既有 0.7 门槛。
Dart 3.14.5 formatter 解析五个变更/新增 Dart 文件通过。

**尚未通过 Flutter 真机验收：** 当前云环境无法下载 pub.dev 依赖，未运行 Flutter analyze、
widget/golden 测试和 Android APK 构建。新增 Flutter 测试覆盖全部姿势纹理解码、
组合动作、固定锚点、同姿势换品种及旧资源释放，等待实际 CI 执行。
离线预览使用原始素材、生成的眼部纹理、同样的局部关节位移公式，不是 Flutter 真机录像。
不应把离线预览当成对完整触摸、性能或帧率的验收。

离线眼部静态对照：[小屋](art/breed-alive-home-preview.jpg) · [专注](art/breed-alive-study-preview.jpg)（原画、追视、闭眼）。

合并前必须在手机上检查开眼/眯眼/连续慢滑/定点停留/左右耳摆动/尾尖摆动，
观察耳根、额头、后爪、尾根、眼角以及猫窝和桌面遮挡；比对原版。
如果眼角、眼睑边缘仍出现异常，优先调整相应品种和姿势的眼睛搜索框与纹理，
不要回退到整张头、尾图层拼接。
