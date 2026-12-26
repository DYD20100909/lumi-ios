/*
 * 拾光 Lumi 管理台 · 部署配置
 *
 * 默认连接正式拾光云。要使用其他管理 API，只需要把下面的地址改成你的服务
 * 根地址（不要带 /admin 后缀）。本地临时测试也可以加 ?api=https://...。
 * 不要在这个文件中放任何密码、token 或私钥。
 */
window.LUMI_ADMIN_CONFIG = Object.assign(
  { apiBase: 'https://lumi.dyd20100909.online' },
  window.LUMI_ADMIN_CONFIG || {},
)
