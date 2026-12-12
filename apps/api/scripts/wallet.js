const el = id => document.getElementById(id)
const wallets = []
let info, connected, deployed, pending, busy = false, verified = false
function status(text, error = false) {
  el('status').className = error ? 'error' : ''
  el('status').textContent = text
}
function stage(index, title, action) {
  document.querySelectorAll('li').forEach((node, i) => {
    node.className = i < index ? 'done' : i === index ? 'active' : ''
  })
  el('step').textContent = title
  el('act').textContent = action || ''
  el('act').hidden = !action
}
function controls() {
  el('act').disabled = busy
  el('wallet').disabled = busy
  el('check').disabled = busy || !info
}
function ready() {
  el('wallet').hidden = wallets.length < 1 || Boolean(connected) || Boolean(pending) || verified
  if (pending) return stage(pending.writeHash ? 2 : 1, '已有交易，继续查询回执', '重新核验')
  if (verified) return stage(3, '合约与首条存证已核验')
  if (!info) return stage(0, '网络状态暂时不可用', '刷新')
  if (connected) {
    if (deployed) return stage(2, '运行时代码一致，请在钱包中确认首次写入', '签名写入摘要')
    return stage(1, '地址和 ME 测试网均已核对', '签名部署合约')
  }
  if (!wallets.length) return stage(0, '未检测到 EVM 浏览器钱包', '重新检测')
  stage(0, '选择持有上方地址的浏览器钱包', '连接并核对网络')
}
function detect() {
  window.dispatchEvent(new Event('eip6963:requestProvider'))
  for (const provider of window.ethereum?.providers || [window.ethereum]) addWallet(provider, '浏览器钱包')
  ready()
  if (!wallets.length) status('请在已连接该账户、支持 EVM 的浏览器中打开此本机地址。手机钱包不会自动连接电脑。')
  else status('连接钱包将请求公开地址。每笔交易均需单独签名。')
}
function addWallet(provider, name) {
  if (!provider?.request || wallets.includes(provider)) return
  el('wallet').add(new Option(name, wallets.length))
  wallets.push(provider)
  if (info && !busy && !pending && !connected && !verified) {
    ready()
    status('连接钱包将请求公开地址。每笔交易均需单独签名。')
  }
}
window.addEventListener('eip6963:announceProvider', event => addWallet(event.detail?.provider, event.detail?.info?.name || 'EVM 钱包'))
window.addEventListener('ethereum#initialized', () => addWallet(window.ethereum, '浏览器钱包'))
async function rpc(route, body) {
  const r = await fetch(route, body ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : {})
  const json = await r.json()
  if (!r.ok) throw Error(json.message || '暂时无法核验交易')
  return json
}
async function checkProvider(wallet, connect) {
  const req = (method, params) => wallet.request({ method, params })
  const [address] = await req(connect ? 'eth_requestAccounts' : 'eth_accounts')
  if (address?.toLowerCase() !== info.owner.toLowerCase()) throw Error('当前钱包地址与部署账户不同。请在钱包里切换账户，再连接。')
  const chainId = '0x' + info.chainId.toString(16)
  if (connect && Number(await req('eth_chainId')) !== info.chainId) {
    try { await req('wallet_switchEthereumChain', [{ chainId }]) }
    catch (e) {
      if (e.code !== 4902) throw e
      await req('wallet_addEthereumChain', [{ chainId, chainName: 'ME Hub Testnet',
        rpcUrls: ['http://118.175.0.249:8545'], nativeCurrency: { name: 'MEC', symbol: 'MEC', decimals: 18 } }])
    }
  }
  if (Number(await req('eth_chainId')) !== info.chainId) throw Error('请切换至 ME Hub 测试网 400。')
  const genesis = await req('eth_getBlockByNumber', ['0x1', false])
  if (genesis?.hash !== info.genesis) throw Error('首个区块与 ME 测试网不符，已停止发送。')
  return chainId
}
function render(list) {
  el('results').replaceChildren()
  for (const [label, text] of list) {
    const dt = document.createElement('dt')
    const dd = document.createElement('dd')
    dt.textContent = label
    dd.textContent = text
    el('results').append(dt, dd)
  }
  el('results').hidden = false
}
const key = () => 'memoanchor:400:' + info.genesis + ':' + info.owner
async function verify(hashes) {
  if (!/^0x[a-fA-F0-9]{64}$/.test(hashes.deploymentHash) ||
      (hashes.writeHash && !/^0x[a-fA-F0-9]{64}$/.test(hashes.writeHash))) throw Error('请输入完整的 EVM 交易哈希。')
  pending = hashes
  el('deploy').value = hashes.deploymentHash
  el('write').value = hashes.writeHash || ''
  localStorage.setItem(key(), JSON.stringify(hashes))
  status('等待交易回执，正在核对发送人、输入和链上代码。不要重复签名。')
  const result = await rpc('/receipt', hashes)
  deployed = result
  pending = null
  verified = Boolean(result.proof)
  const rows = [['合约地址', result.registry], ['部署区块', result.deploymentBlock], ['部署交易', result.deploymentHash]]
  if (verified) {
    rows.push(['存证区块', result.proof.blockNumber], ['存证交易', result.proof.txHash], ['回读摘要', result.proof.readBack])
    status('已核对 Anchored 事件，回读的第 1 版摘要匹配。核验凭据已保存到本机。')
  } else {
    rows.push(['待写摘要', result.root])
    status('合约已部署。首次写入的摘要由部署记录生成，不包含会议正文。')
  }
  render(rows)
  if (result.configSaved === false) status('已核验，原有配置保持不变。请将 ME_REGISTRY 设为上方合约地址。')
}
async function run(task) {
  if (busy) return
  busy = true
  controls()
  try { await task() } catch (e) {
    status(e.code === 4001 ? '钱包已取消操作。' : e.message || '连接失败，请重试。', true)
  } finally { busy = false; ready(); controls() }
}
el('check').onclick = () => run(() => verify({ deploymentHash: el('deploy').value.trim(), writeHash: el('write').value.trim() || undefined }))
el('act').onclick = () => run(async () => {
  if (!info) return location.reload()
  if (pending) return verify(pending)
  if (!wallets.length) return detect()
  if (!connected) {
    const wallet = wallets[Number(el('wallet').value)]
    await checkProvider(wallet, true)
    connected = wallet
    status(deployed ? '首次写入仅使用测试摘要。' : '即将创建 MemoryRegistry，交易金额为 0 MEC。')
    return
  }
  const wallet = connected
  let chainId
  try { chainId = await checkProvider(wallet, false) } catch (e) { connected = undefined; throw e }
  status('请在钱包中核对本次交易。')
  const tx = { ...(deployed || info).request, chainId }
  const hash = await wallet.request({ method: 'eth_sendTransaction', params: [tx] })
  await verify(deployed ? { deploymentHash: deployed.deploymentHash, writeHash: hash } : { deploymentHash: hash })
})
run(async () => {
  info = await rpc('/info')
  el('balance').textContent = info.balance + ' MEC'
  el('me').textContent = info.meAddress
  el('evm').textContent = info.owner
  el('cost').textContent = Number(info.gas).toLocaleString('en-US') + ' gas · 约 ' + info.fee + ' MEC'
  el('runtime').textContent = info.runtimeHash
  detect()
  const saved = localStorage.getItem(key())
  if (saved) await verify(JSON.parse(saved))
})
