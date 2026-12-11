# 香港服

在已授权的香港机上先用 `ss -ltn` 确认本机 9181 可用。将本目录的 world.py 安装到 /opt/jiuxiao-world/world.py，服务单元安装到 /etc/systemd/system/jiuxiao-world.service。运行 systemctl daemon-reload 和 systemctl enable --now jiuxiao-world，然后检查 http://127.0.0.1:9181/healthz。

在现有 play.wushanlingqi.com 的 Caddy 站点块内加入下列独立路由，保留现有配置并在重载前执行 caddy validate。

```caddy
handle_path /jiuxiao/* {
    reverse_proxy 127.0.0.1:9181
}
```

验收 https://play.wushanlingqi.com/jiuxiao/healthz、原游戏 /healthz 以及两台设备的合击。共享妖兽血量与累计贡献保存在 /var/lib/jiuxiao-world/world.sqlite。客户端以设备随机生成的匿名令牌识别玩家。
