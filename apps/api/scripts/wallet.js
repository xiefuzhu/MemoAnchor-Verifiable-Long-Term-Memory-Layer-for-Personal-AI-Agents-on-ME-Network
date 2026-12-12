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
  if (pending) return stage(pending.writeHash ? 2 : 1, 'A transaction is waiting for verification', 'Check receipt')
  if (verified) return stage(3, 'Registry and first anchor verified')
  if (!info) return stage(0, 'Network unavailable', 'Refresh')
  if (connected) {
    if (deployed) return stage(2, 'Runtime verified. Confirm the first write in the wallet.', 'Sign first anchor')
    return stage(1, 'Account and ME testnet verified', 'Sign deployment')
  }
  if (!wallets.length) return stage(0, 'No browser wallet detected', 'Try again')
  stage(0, 'Select a wallet for the address above', 'Connect and verify network')
}
function detect() {
  window.dispatchEvent(new Event('eip6963:requestProvider'))
  for (const provider of window.ethereum?.providers || [window.ethereum]) addWallet(provider, 'Browser wallet')
  ready()
  if (!wallets.length) status('Open this local page in an EVM-enabled browser with this account. Phone wallets need a separate connection.')
  else status('Connecting requests your public address. Review and sign each transaction separately.')
}
function addWallet(provider, name) {
  if (!provider?.request || wallets.includes(provider)) return
  el('wallet').add(new Option(name, wallets.length))
  wallets.push(provider)
  if (info && !busy && !pending && !connected && !verified) {
    ready()
    status('Connecting requests your public address. Review and sign each transaction separately.')
  }
}
window.addEventListener('eip6963:announceProvider', event => addWallet(event.detail?.provider, event.detail?.info?.name || 'EVM wallet'))
window.addEventListener('ethereum#initialized', () => addWallet(window.ethereum, 'Browser wallet'))
async function rpc(route, body) {
  const r = await fetch(route, body ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : {})
  const json = await r.json()
  if (!r.ok) throw Error(json.message || 'Unable to verify the transaction yet')
  return json
}
async function checkProvider(wallet, connect) {
  const req = (method, params) => wallet.request({ method, params })
  const [address] = await req(connect ? 'eth_requestAccounts' : 'eth_accounts')
  if (address?.toLowerCase() !== info.owner.toLowerCase()) throw Error('Switch to the deployment account in your wallet and reconnect.')
  const chainId = '0x' + info.chainId.toString(16)
  if (connect && Number(await req('eth_chainId')) !== info.chainId) {
    try { await req('wallet_switchEthereumChain', [{ chainId }]) }
    catch (e) {
      if (e.code !== 4902) throw e
      await req('wallet_addEthereumChain', [{ chainId, chainName: 'ME Hub Testnet',
        rpcUrls: ['http://118.175.0.249:8545'], nativeCurrency: { name: 'MEC', symbol: 'MEC', decimals: 18 } }])
    }
  }
  if (Number(await req('eth_chainId')) !== info.chainId) throw Error('Switch to ME Hub testnet 400.')
  const genesis = await req('eth_getBlockByNumber', ['0x1', false])
  if (genesis?.hash !== info.genesis) throw Error('The first block differs from ME testnet. Sending stopped.')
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
      (hashes.writeHash && !/^0x[a-fA-F0-9]{64}$/.test(hashes.writeHash))) throw Error('Enter the full EVM transaction hash.')
  pending = hashes
  el('deploy').value = hashes.deploymentHash
  el('write').value = hashes.writeHash || ''
  localStorage.setItem(key(), JSON.stringify(hashes))
  status('Waiting for the receipt and checking sender, input and code. Do not sign again.')
  const result = await rpc('/receipt', hashes)
  deployed = result
  pending = null
  verified = Boolean(result.proof)
  const rows = [['Registry', result.registry], ['Deploy block', result.deploymentBlock], ['Deploy transaction', result.deploymentHash]]
  if (verified) {
    rows.push(['Anchor block', result.proof.blockNumber], ['Anchor transaction', result.proof.txHash], ['Verified root', result.proof.readBack])
    status('The Anchored event and version one root match. Evidence was saved locally.')
  } else {
    rows.push(['Proposed root', result.root])
    status('Registry deployed. The first root is derived from the deployment record. It contains no meeting text.')
  }
  render(rows)
  if (result.configSaved === false) status('Verified. Your existing settings were preserved. Set ME_REGISTRY to the address above.')
}
async function run(task) {
  if (busy) return
  busy = true
  controls()
  try { await task() } catch (e) {
    status(e.code === 4001 ? 'Wallet request cancelled.' : e.message || 'Connection failed. Try again.', true)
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
    status(deployed ? 'The first write uses a test commitment.' : 'The wallet will create MemoryRegistry with a value of zero MEC.')
    return
  }
  const wallet = connected
  let chainId
  try { chainId = await checkProvider(wallet, false) } catch (e) { connected = undefined; throw e }
  status('Review the transaction in your wallet.')
  const tx = { ...(deployed || info).request, chainId }
  const hash = await wallet.request({ method: 'eth_sendTransaction', params: [tx] })
  await verify(deployed ? { deploymentHash: deployed.deploymentHash, writeHash: hash } : { deploymentHash: hash })
})
run(async () => {
  info = await rpc('/info')
  el('balance').textContent = info.balance + ' MEC'
  el('me').textContent = info.meAddress
  el('evm').textContent = info.owner
  el('cost').textContent = Number(info.gas).toLocaleString('en-US') + ' gas · about ' + info.fee + ' MEC'
  el('runtime').textContent = info.runtimeHash
  detect()
  const saved = localStorage.getItem(key())
  if (saved) await verify(JSON.parse(saved))
})
