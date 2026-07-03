# OpenFleX 私人整仓说明

这个仓库现在已经切到 **Git submodule 方案**。

目标很直接：

- 外层仓库负责保存你的整体目录结构、README、构建脚本和辅助文件
- `openflex_all/` 下面的 32 个官方源码仓，全部作为正式 submodule 管理
- 拉完整代码时，直接用 Git 原生递归克隆

---

## 拉取完整代码

首次克隆：

```bash
git clone --recurse-submodules <你的外层仓库地址>
cd <repo-root>
```

如果你已经执行过普通 `git clone`，补一次递归初始化即可：

```bash
git submodule update --init --recursive
```

更新外层仓库后，如果 submodule 指针有变化，再执行：

```bash
git submodule update --init --recursive
```

---

## 仓库结构

```text
repo-root/
├── .gitmodules
├── openflex_all/
│   ├── openflex_drivers/                 # submodule
│   ├── openflex_maps/                    # 普通目录，可为空
│   ├── openflex_models/                  # 普通目录，可为空
│   ├── openflex_vr_apk/                  # submodule
│   └── openflex_ws/
│       └── src/
│           ├── OpenFleX/                 # submodule
│           ├── openflex_EXO/             # submodule
│           ├── openflex_vla/             # submodule
│           ├── openflex_vr_bridge/       # submodule
│           ├── openflex_armx/
│           ├── openflex_chassis/
│           ├── openflex_head/
│           ├── openflex_integrated/
│           └── openflex_lift_slide/
├── scripts/
│   └── install_and_build_openflex.sh
├── tests/
└── README.md
```

当前有：

- **32 个 submodule**
- `openflex_ws/src` 下 **48 个 ROS 2 包**

---

## 环境要求

推荐环境：

- Ubuntu 22.04
- ROS 2 Humble
- `git`
- `python3`, `pip3`
- `colcon`

如果你在容器里用，继续沿用你之前的 ROS Humble 容器即可。

---

## 初始化流程

### 1. 克隆完整仓库

```bash
git clone --recurse-submodules <你的外层仓库地址>
cd <repo-root>
```

### 2. 安装依赖并编译

首次完整安装：

```bash
./scripts/install_and_build_openflex.sh --openflex
```

只安装依赖：

```bash
./scripts/install_and_build_openflex.sh --install-deps
```

只编译：

```bash
./scripts/install_and_build_openflex.sh --build
```

### 3. Source 环境

每次新开终端后：

```bash
source /opt/ros/humble/setup.bash
source /abs/path/to/<repo-root>/openflex_all/openflex_ws/install/setup.bash
```

如果你当前就在仓库根目录：

```bash
source /opt/ros/humble/setup.bash
source openflex_all/openflex_ws/install/setup.bash
```

---

## 更新流程

### 更新外层仓库

```bash
git pull
git submodule update --init --recursive
```

### 更新到 submodule 记录的新版本后重新构建

```bash
./scripts/install_and_build_openflex.sh --build
```

### 如果你自己想手动跟进某个 submodule 的上游

这是开发动作，不是普通使用动作。你需要先进入对应 submodule，再单独 fetch / checkout / commit 外层指针。

---

## 常用运行命令

下面这些命令默认你已经执行过：

```bash
source /opt/ros/humble/setup.bash
source openflex_all/openflex_ws/install/setup.bash
cd openflex_all/openflex_ws
```

### 1. 整机仿真 / Fake Hardware

```bash
ros2 launch openarmx_integrated_bringup integrated_robot_bringup.launch.py \
  use_fake_hardware:=true
```

关闭 RViz：

```bash
ros2 launch openarmx_integrated_bringup integrated_robot_bringup.launch.py \
  use_fake_hardware:=true \
  use_rviz:=false
```

### 2. 整机真实硬件启动

```bash
ros2 launch openarmx_integrated_bringup integrated_robot_bringup.launch.py \
  use_fake_hardware:=false \
  chassis_steering_can:=can5 \
  chassis_driving_can:=can4 \
  left_arm_can:=can1 \
  right_arm_can:=can0 \
  lift_can:=can3 \
  head_can:=can2
```

### 3. 整机 GUI

```bash
ros2 run openflex_gui openflex_gui
```

如需桌面启动器：

```bash
./scripts/install_and_build_openflex.sh --desktop
```

### 4. VR 遥操作

```bash
ros2 launch openarmx_integrated_bringup integrated_vr_teleop.launch.py \
  vr_chassis:=false
```

启用 VR 控制底盘：

```bash
ros2 launch openarmx_integrated_bringup integrated_vr_teleop.launch.py \
  vr_chassis:=true
```

### 5. 底盘单独驱动

```bash
ros2 launch swerve_bringup swerve_drive.launch.py
```

另开终端做键盘控制：

```bash
ros2 run swerve_bringup swerve_teleop.py
```

### 6. 建图

```bash
export MAP_NAME=your_map
mkdir -p "$HOME/MID_360_nav/openflex_maps/3d/$MAP_NAME"

ros2 launch swerve_navigation mapping.launch.py
```

启用 D435：

```bash
ros2 launch swerve_navigation mapping.launch.py use_camera:=true
```

保存 3D 地图：

```bash
ros2 service call /pgo/save_maps interface/srv/SaveMaps \
  "{file_path: '$HOME/MID_360_nav/openflex_maps/3d/$MAP_NAME', save_patches: true}"
```

### 7. 导航

```bash
ros2 launch swerve_navigation full_system.launch.py \
  pcd_path:="$HOME/MID_360_nav/openflex_maps/3d/$MAP_NAME/map.pcd" \
  map_yaml:="$HOME/MID_360_nav/openflex_maps/2d/$MAP_NAME/map.yaml" \
  initial_pose:="[0.0,0.0,0.0,0.0,0.0,0.0]"
```

### 8. 头部视觉到 VR

```bash
ros2 launch openarmx_head_visio_h264 d435i_vr.launch.py
```

### 9. 常用检查

```bash
ros2 control list_controllers
ros2 topic hz /joint_states
ros2 topic list | grep -E "cmd_vel|joint_states|controller|lift|head"
ros2 topic hz /odom_safe
ros2 topic hz /scan
```

---

## 构建脚本说明

现在只保留一条脚本：

```bash
./scripts/install_and_build_openflex.sh
```

常用模式：

```bash
./scripts/install_and_build_openflex.sh --openflex
./scripts/install_and_build_openflex.sh --install-deps
./scripts/install_and_build_openflex.sh --build
./scripts/install_and_build_openflex.sh --desktop
./scripts/install_and_build_openflex.sh --camera
./scripts/install_and_build_openflex.sh --lidar
./scripts/install_and_build_openflex.sh --kcan
./scripts/install_and_build_openflex.sh --vr
```

它只负责：

- 安装系统依赖
- 安装 `.deb` / `.whl`
- 相机配置
- 雷达配置
- KCAN 安装
- `colcon build`
- 桌面启动器

它不负责源码同步，因为源码同步已经交给 Git submodule。

---

## 功能和包总览

### 1. `openflex_integrated`

关键包：

- `openarmx_integrated_bringup`
- `openarmx_integrated_description`
- `openflex_gui`

功能：

- 整机 bringup
- fake hardware 仿真
- 整机 GUI
- VR 遥操作总入口

### 2. `openflex_armx`

关键包：

- `openarmx`
- `openarmx_bringup`
- `openarmx_hardware`
- `openarmx_gravity_comp`
- `openarmx_bimanual_moveit_config`
- `openarmx_description`
- `openarmx_teleop_vr`
- `openarmx_teach`
- `openarmx_joint_slider_panel`
- `openarmx_gripper_panel`
- `openarmx_kp_kd_panel`
- `openarmx_battery_monitor`
- `openarmx_preview_bringup`

功能：

- 双臂 ros2_control
- 重力补偿
- MoveIt 双臂配置
- VR 遥操作
- 调参与教学工具

### 3. `openflex_head`

关键包：

- `openarmx_head_bringup`
- `openarmx_head_description`
- `openarmx_head_hardware`
- `openarmx_head_teleop_vr_pico`
- `openarmx_head_joint_slider_panel`
- `openarmx_head_visio_h264`

功能：

- 头部控制
- VR 头部跟踪
- 视频流转发

### 4. `openflex_lift_slide`

关键包：

- `lift_slide_bringup`
- `lift_slide_description`
- `lift_slide_driver`
- `lift_slide_msgs`
- `lift_slide_panel`

功能：

- 升降台控制
- 升降台回零
- 升降台面板

### 5. `openflex_chassis`

关键包：

- `interface`
- `swerve_description`
- `swerve_hardware`
- `swerve_controller`
- `swerve_bringup`
- `livox_ros_driver2`
- `nmpc_controller`
- `pointcloud_to_laserscan`
- `swerve_navigation`
- `pcd2pgm`
- `vikit_common`
- `vikit_ros`
- `vikit_py`
- `fastlio2`
- `fast_livo`
- `icp_registration`
- `pgo`
- `hba`

功能：

- 四转四驱底盘控制
- Livox MID360
- 建图、定位、导航

### 6. `openflex_vr_bridge`

功能：

- VR 位姿桥接

### 7. `openflex_EXO`

关键包：

- `openflex_teleop_exo`
- `openflex_teleop_exo_speed_panel`

功能：

- 外骨骼遥操作

### 8. `openflex_vla`

功能：

- VLA / 具身智能相关源码仓

说明：

- 是否参与构建取决于当前依赖是否满足

### 9. `openflex_drivers`

功能：

- 驱动 `.deb`
- Python 驱动 `.whl`

### 10. `openflex_vr_apk`

功能：

- Pico APK
- Quest APK

---

## 故障排查

### `ros2` 找不到包

先确认：

```bash
source /opt/ros/humble/setup.bash
source openflex_all/openflex_ws/install/setup.bash
```

### 某个 submodule 目录是空的

执行：

```bash
git submodule update --init --recursive
```

### 编译后仍然找不到包

```bash
./scripts/install_and_build_openflex.sh --build
source /opt/ros/humble/setup.bash
source openflex_all/openflex_ws/install/setup.bash
```

### 想确认 submodule 是否齐了

```bash
git submodule status --recursive
```

当前应看到 **32 个 submodule**。
