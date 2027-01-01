import assert from 'node:assert/strict';import {calculateMonths as c} from '../src/lib/v3-cm3-months.ts';
const sea=(eligible,senior)=>({kind:'Sea',eligible,senior}),shore=(eligible)=>({kind:'Shore',eligible,senior:'0'});
assert.equal(c([]).status,'pending');assert.equal(c([sea('','0')]).status,'pending');assert.equal(c([sea('0','0')]).status,'not_met');
assert.equal(c([sea('24','12'),shore('12')]).status,'met');assert.equal(c([sea('24','12'),shore('20')]).total,36);assert.equal(c([sea('24','12'),shore('20')]).excluded,8);
assert.equal(c([sea('23.999999','12'),shore('12')]).status,'not_met');assert.equal(c([sea('24','11.999999'),shore('12')]).status,'not_met');assert.equal(c([sea('36','12')]).status,'met');
assert.equal(c([sea('24','25')]).status,'invalid');assert.equal(c([sea('-1','0')]).status,'invalid');assert.equal(c([sea('','12')]).status,'invalid');assert.equal(c([{kind:'Shore',eligible:'12',senior:'1'}]).status,'invalid');
assert.equal(c([sea('12.1','6.1'),sea('11.9','5.9'),shore('12')]).status,'met');console.log('14 CM3 workbook aggregation checks passed');
