// Exercise the actual plan through Buddies. No checkout, GPU or provider dispatches.
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { createRequire } from 'node:module';
import { homedir, tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const require = createRequire(join(homedir(),'git/buddies/package.json'));
await import(require.resolve('tsx'));
const { loadWorkflow, normalizeContract, runInContext } = require('./server/src/expedition/author.ts');
const { modelOf } = require('./server/src/expedition/call.ts');
const plan = await loadWorkflow(resolve('tools/loft-verify/visual_expedition/ravine.workflow.ts'));
const contract = normalizeContract(plan,process.cwd());
const base='0'.repeat(40), one='1'.repeat(40), two='2'.repeat(40);
const key = {HA:'Htwo',HB:'Hcontrol',HC:'Hone',HD:'Ravine',WA:'Wone',WB:'Wtwo',WC:'Wcontrol'};
for (const [scenario,expected,count] of [
  ['clear',one,2], ['disputed',two,3], ['tie',null,2], ['reference',null,2],
  ['waterline regression',null,2], ['missing',/NEED_EVIDENCE/,2], ['failed capture',/control/,0],
]) {
  const dir = mkdtempSync(join(tmpdir(),'loft-round-'));
  let cost=0, judges=0;
  const panel='3'.repeat(40), diagnostic='4'.repeat(40);
  const dispatch = async c => {
    const pass = (out,commit=base)=>({t:'passed',ref:{id:c.key,commit,base},out});
    cost+=c.usd;
    if (c.t==='command') {
      assert.deepEqual(c.needs,['capture']);
      assert.deepEqual(c.inputs,{});
      if (scenario==='failed capture') return {t:'errored',why:'Missing binary'};
      const start=c.key==='control';
      if (!start) assert(c.command.endsWith('round-abcdef '+one+' '+two));
      return pass({id:'round-abcdef',dir,base,scope:{shape:"valley",light:"water"},panel:start?diagnostic:panel,key:start?{}:key});
    }
    modelOf(c.by);
    assert(!c.web && !c.agents);
    if (c.key==='diagnose') {
      assert.equal(c.baseCommit,diagnostic);
      return pass({firstRead:'depth',protect:'water',shape:'ridge',light:'sun',rival:'botany'});
    }
    if (c.checkout) {
      assert.match(c.modeSuffix,/code only/);
      return pass({cause:'mock',intervention:'mock',predictionWithUnits:'mock',failure:'mock'},
        c.key==='build/shape' ? one : two);
    }
    assert.equal(c.baseCommit,panel);
    assert.doesNotMatch(c.brief,/Ravine|Hcontrol|Hone|Htwo|build\//);
    assert.deepEqual(c.inputs,{});
    const i=judges++;
    const other=scenario==='disputed' && i>0;
    const ranks=[other?1:2,3,other?2:1,4,1,2,3];
    if (scenario==='tie') ranks[0]=1;
    if (scenario==='reference') [ranks[2],ranks[3]]=[4,1];
    if (scenario==='waterline regression') [ranks[4],ranks[6]]=[3,1];
    const images=Object.keys(key).map((id,j)=>({id,rank:ranks[j],strongestRegion:'x',weakestRegion:'y'}));
    return pass({images,missing:scenario==='missing'?['HC']:[],rejectOpening:false,reason:'z',nextTest:'a'});
  };
  try {
    const go=()=>runInContext({contract,dispatch},()=>plan.run());
    if (expected instanceof RegExp) {
      await assert.rejects(go,expected);
      assert.deepEqual(readdirSync(dir),[]);
    } else {
      await go();
      const result=JSON.parse(readFileSync(join(dir,'verdict.json')));
      assert.equal(result.recommendedCommit,expected);
      assert.equal(result.disposition,expected?'HUMAN_REVIEW':'PIVOT');
    }
    assert.equal(judges,count);
    assert(cost<=contract.budget.usd);
    if (!count) assert.equal(cost,0);
    console.log('PASS',scenario);
  } finally { rmSync(dir,{recursive:true,force:true}); }
}
