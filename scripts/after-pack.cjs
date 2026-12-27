const { execFileSync } = require('node:child_process')
const path = require('node:path')

/**
 * macOS 上没有 Developer ID 证书时，electron-builder 会跳过签名；
 * 但 arm64 应用如果外层签名与 Info.plist 不一致会打不开。
 * 这里先用 ad-hoc 签名兜底；如果配置了正式证书，electron-builder 之后会用正式签名覆盖。
 */
module.exports = async function afterPack(context) {
  if (context.electronPlatformName !== 'darwin') return
  if (process.env.CSC_IDENTITY_AUTO_DISCOVERY === 'false') return

  const appName = context.packager.appInfo.productFilename
  const appPath = path.join(context.appOutDir, `${appName}.app`)
  execFileSync('codesign', ['--force', '--deep', '--sign', '-', appPath], { stdio: 'inherit' })
}
