// Execute the full sequence in ONE eth_call. This script has no transaction sender.
import assert from 'node:assert/strict'
import { randomBytes } from 'node:crypto'
import solc from 'solc'
import { bytesToHex, decodeAbiParameters, encodeDeployData, getAddress, getContractAddress,
  parseAbi, parseAbiParameters, toFunctionSelector, type Hex } from 'viem'
import { agentKey, Registry } from '../src/chain.ts'
import { registryAddress } from '../src/config.ts'
import { checkpoint, editNote, record, rootOf, type Workspace } from '../src/memory.ts'
import { meTestnet, saveEvidence } from './me-testnet.ts'

const source=`// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

interface Registry {
    function append(bytes32,uint64,bytes32,bytes32) external;
    function approve(bytes32,uint64,bytes32,bytes32,bytes32) external;
    function rootAt(address,bytes32,uint64) external view returns (bytes32);
    function head(address,bytes32) external view returns (uint64);
}
contract PersonalReplay {
    constructor(Registry r, bytes32 agent, bytes32[8] memory p) {
        r.append(agent, 0, p[0], p[1]);
        r.append(agent, 1, p[2], p[3]);
        bytes4 stale;
        try r.approve(agent, 1, p[0], p[4], p[5]) { revert("old memory accepted"); }
        catch(bytes memory reason) { stale=bytes4(reason); }
        r.approve(agent, 2, p[2], p[6], p[7]);
        bytes memory result=abi.encode(address(this),r.head(address(this),agent),
            r.rootAt(address(this),agent,1),r.rootAt(address(this),agent,2),stale);
        assembly { return(add(result,32),mload(result)) }
    }
}`
const build=JSON.parse(solc.compile(JSON.stringify({
  language:'Solidity',sources:{'PersonalReplay.sol':{content:source}},
  settings:{evmVersion:'paris',optimizer:{enabled:true},outputSelection:{'*':{'*':['evm.bytecode.object']}}}
})))
const bytecode=('0x'+build.contracts['PersonalReplay.sol'].PersonalReplay.evm.bytecode.object) as Hex
const {client,chainId}=await meTestnet()
const registry=registryAddress()
const chain=new Registry(client,{chainId,registry})
await chain.check()
const block=await client.getBlock()
const account=getAddress(bytesToHex(randomBytes(20)))
const owner=getContractAddress({from:account,nonce:0n})
const scope={owner,agentId:'personal-replay'}
const state:Workspace={versions:[],actions:[]}
editNote(state,{title:'出行偏好',body:'跨城优先高铁。',tags:['出行']})
const first=checkpoint(scope,state)
// Only the parent root and version are needed for a second candidate in this ephemeral run.
const secondState:Workspace={versions:[],actions:[],work:{notes:first.notes,restoredFrom:null}}
editNote(secondState,{title:'行程隐私',body:'对外分享时隐去家庭地址。',links:[first.notes[0].id]})
const {root:unused,...draft}=checkpoint(scope,secondState)
const updated={...draft,version:2,parentRoot:first.root}
const second={...updated,root:rootOf(updated)}
const previous=record(scope,first,'reported','travel.preview','Earlier input',{version:1},{shared:false})
const current=record(scope,second,'reported','travel.preview','Current input',{version:2},{shared:false})
const data=encodeDeployData({
  abi:parseAbi(['constructor(address,bytes32,bytes32[8])']),bytecode,
  args:[registry,agentKey(scope.agentId),[first.root,first.operationId,second.root,second.operationId,
    previous.id,previous.digest,current.id,current.digest]]
})
const result=await client.call({account,data,blockNumber:block.number})
assert.ok(result.data)
const [caller,version,v1,v2,stale]=decodeAbiParameters(parseAbiParameters('address,uint64,bytes32,bytes32,bytes4'),result.data)
assert.equal(caller,owner)
assert.equal(version,2n)
assert.equal(v1,first.root)
assert.equal(v2,second.root)
assert.equal(stale,toFunctionSelector('StaleVersion(uint64,uint64)'))
assert.equal(await chain.head(scope),0)
const evidence={mode:'eth_call',broadcast:false,chainId,registry,blockNumber:String(block.number),
  blockHash:block.hash,caller,agentId:scope.agentId,v1,v2,stale,acceptedDigest:current.digest,persistedHead:0}
console.log(evidence)
console.log('Local simulation record:',saveEvidence('personal-me-call',evidence))
