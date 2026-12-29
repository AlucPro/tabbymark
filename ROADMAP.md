# TabbyMark roadmap

This page tracks work that is being repaired, what comes next, and what still needs verification. It does not promise a release date. 中文说明见各小节后半段。

## In progress

- Prepare the next product candidate: export preparation isolation, IME save boundaries, keyboard access, large-document messaging, and private settings permissions. Related reports: [#8](https://github.com/AlucPro/tabbymark/issues/8), [#11](https://github.com/AlucPro/tabbymark/issues/11), [#13](https://github.com/AlucPro/tabbymark/issues/13), [#14](https://github.com/AlucPro/tabbymark/issues/14), [#15](https://github.com/AlucPro/tabbymark/issues/15).

下一修正版仍在准备：导出准备期隔离、输入法组合期间的保存边界、键盘操作、大文稿提示和配置权限。关联 [#8](https://github.com/AlucPro/tabbymark/issues/8)、[#11](https://github.com/AlucPro/tabbymark/issues/11)、[#13](https://github.com/AlucPro/tabbymark/issues/13)、[#14](https://github.com/AlucPro/tabbymark/issues/14)、[#15](https://github.com/AlucPro/tabbymark/issues/15)。

## Next

- Finish independent test-suite reporting and verify that the exact tested archive can be checked and installed. [#2](https://github.com/AlucPro/tabbymark/issues/2) · [#3](https://github.com/AlucPro/tabbymark/issues/3) · [#5](https://github.com/AlucPro/tabbymark/issues/5)
- Make the Chinese-first install, limits, and feedback path easy to find before a community preview. [#4](https://github.com/AlucPro/tabbymark/issues/4) · [#6](https://github.com/AlucPro/tabbymark/issues/6) · [#12](https://github.com/AlucPro/tabbymark/issues/12)

下一步：分别呈现测试套件结果，并核验测试包能够按对应摘要安装；完善下载前的简体中文安装说明、功能限制和反馈入口。关联 issue 如上。

## To verify

- Real Chinese and Japanese input methods during composition.
- VoiceOver, system keyboard navigation, narrow windows, and 200% zoom.
- Clean install and upgrade on macOS 14 and 15; public sample exports from the final candidate.

仍待验收：真实中文与日文输入法；VoiceOver、系统键盘导航、窄窗口和 200% 放大；macOS 14/15 全新安装与升级；由最终候选包生成的公开样例。官网改动与部署由另一个维护流程负责，本路线图不覆盖。

本地工作区的改动还不是正式发布包。CI 与发行核验完成后再更新状态。
