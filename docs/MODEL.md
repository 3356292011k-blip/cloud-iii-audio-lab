# 三维耳机展示

模型由 `Sources/HeadphoneModelView.swift` 在本机生成，为参考 Cloud III 外形的原创近似建模，不包含官方 CAD 或第三方模型资源。产品结构参考 [HyperX Cloud III 产品页](https://hyperx.com/collections/gaming-headsets/products/hyperx-cloud-iii-wired-gaming-headset)。

当前模型使用圆角截面沿弧线构造头梁和内衬；耳垫使用椭圆软垫曲面，带轻微褶皱、接缝与程序生成的皮革法线细纹。耳罩由多层截面形成外壳和浅凸侧盖，金属支架与麦克风使用连续曲线，补有转轴、调节刻度及近似控制件。法线细纹使用固定种子在本机生成，不加载网络素材。

进场为 2.4 秒的实体旋转，完成后模型保持静止；拖动查看角度，双击重播。减少动态效果开启时直接显示最终姿态。展示结束时停止 SceneKit 播放，声波在独立视图刷新，不逐帧重建模型，不影响音频算法。
