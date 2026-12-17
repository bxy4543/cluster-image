# Higress v2.1.3-sealos.2

在本目录执行以下命令。初始化脚本下载并校验 Higress 2.1.3 Chart，Sealos 构建时收集离线镜像。

```bash
bash init.sh amd64 higress v2.1.3-sealos.2
image=localhost/labring/higress:v2.1.3-sealos.2
sealos build --platform linux/amd64 -t "$image" .
```

默认执行 `sealos run "$image"`，使用 Helm 安装到 `higress-system`，release 名为 `higress`。省略全部 TLS 参数时，安装脚本不读写 `higress-https`。升级时请沿用现有的 `NAME` 和 `NAMESPACE`。

下例配置 external 入口，将 NodePort 30443 转发到 443。先将示例域名和 Secret 替换为实际值，确保 Higress 控制器有权读取该 TLS Secret。

```bash
sealos run --env NAME=higress-external --env NAMESPACE=higress-external \
  --env FALLBACK_FOR_INVALID_SECRET=true \
  --env TLS_SECRET=certificates/wildcard-cert \
  --env TLS_DOMAIN=example.com \
  --env HELM_OPTS="--set global.ingressClass=external \
    --set higress-core.gateway.service.type=NodePort \
    --set higress-core.gateway.service.ports[0].name=https \
    --set higress-core.gateway.service.ports[0].port=443 \
    --set higress-core.gateway.service.ports[0].targetPort=443 \
    --set higress-core.gateway.service.ports[0].nodePort=30443" \
  "$image"
```

- `FALLBACK_FOR_INVALID_SECRET` 可单独传入，使用 `true` 开启无效 Secret 回退，使用 `false` 关闭。省略时保留已有值。
- `TLS_DOMAIN` 和 `TLS_SECRET` 必须同时提供。填写裸域和 `namespace/name`，脚本会同时配置裸域与通配域（如 `example.com` 和 `*.example.com`）。
- 启用任一 TLS 参数时，安装端需要 Bash、Helm 3 和 kubectl，以及目标命名空间的 ConfigMap 读取、创建和补丁权限。升级复用已有 Helm 值，默认关闭控制器自动 HTTPS。Helm 成功后脚本独立合并 `higress-https` 的 `data.cert`，保留已有 `automaticHttps`，缺失时设为 `false`。此步骤失败不会回滚 Helm，可排查后重试。
