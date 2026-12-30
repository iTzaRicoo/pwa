// nep-pkgs.tailscale.com en nep-GitHub voor test/scripts.test.sh
const http=require('http'),fs=require('fs'),path=require('path'),crypto=require('crypto'),{execSync}=require('child_process');
const W=process.argv[2],PORT=+process.argv[3],files={};
for(const v of ['1.106.6','1.80.3']){const d=path.join(W,'pk','tailscale_'+v+'_arm');fs.mkdirSync(d,{recursive:true});
 for(const b of ['tailscale','tailscaled'])fs.copyFileSync(path.join(__dirname,b),path.join(d,b));
 execSync(`tar czf tailscale_${v}_arm.tgz tailscale_${v}_arm`,{cwd:path.join(W,'pk')});
 const t=fs.readFileSync(path.join(W,'pk','tailscale_'+v+'_arm.tgz'));files['/stable/tailscale_'+v+'_arm.tgz']=t;
 files['/stable/tailscale_'+v+'_arm.tgz.sha256']=Buffer.from((process.env.BAD_SHA?'0'.repeat(64):crypto.createHash('sha256').update(t).digest('hex'))+'\n')}
http.createServer((q,r)=>{const u=q.url.split('?')[0];fs.appendFileSync(path.join(W,'pkgs.log'),q.url+'\n');
 if(u=='/stable/'){r.writeHead(200);return r.end(JSON.stringify({TarballsVersion:'1.106.6'}))}
 // nep-HomeWizard P1-meter (lokale API v1); HW_OFF=1 in de map W: API uit; gas via "external" als HW_EXT bestaat
 if(u=='/api'){r.writeHead(200);return r.end(JSON.stringify({product_type:'HWE-P1',product_name:'P1 meter',serial:'5c2fafabcdef',firmware_version:'6.0204',api_version:'v1'}))}
 if(u=='/api/v1/data'){if(fs.existsSync(path.join(W,'HW_OFF'))){r.writeHead(403);return r.end('{"error":{"id":202,"description":"API disabled"}}')}
  const k=+(fs.existsSync(path.join(W,'HW_KWH'))?fs.readFileSync(path.join(W,'HW_KWH'),'utf8'):'1000');
  const d={smr_version:50,meter_model:'ISKRA 2M550T-1012',wifi_ssid:'Thuis',wifi_strength:90,total_power_import_t1_kwh:k,total_power_import_t2_kwh:fs.existsSync(path.join(W,'HW_T2'))?+fs.readFileSync(path.join(W,'HW_T2'),'utf8'):2*k,total_power_export_t1_kwh:1.5,total_power_export_t2_kwh:3.25,active_power_w:-250,active_power_l1_w:-250};
  if(fs.existsSync(path.join(W,'HW_EXT')))d.external=[{unique_id:'abc',type:'water_meter',timestamp:1,value:99.9,unit:'m3'},{unique_id:'def',type:'gas_meter',timestamp:230118130505,value:4321.123,unit:'m3'}];
  else{d.total_gas_m3=1234.567;d.gas_timestamp=230118130505}
  r.writeHead(200);return r.end(JSON.stringify(d))}
 if(files[u]){r.writeHead(200);return r.end(files[u])}r.writeHead(404);r.end()}).listen(PORT);
// nep-HomeWizard Energy Socket (poort+5) en Watermeter (poort+6)
let sk={power_on:true,switch_lock:false,brightness:255};
http.createServer((q,r)=>{const j=o=>{r.writeHead(200);r.end(JSON.stringify(o))};
 if(q.url=='/api')return j({product_type:'HWE-SKT',serial:'aabbcc',firmware_version:'4.07',api_version:'v1'});
 if(q.url=='/api/v1/data')return j({wifi_ssid:'x',wifi_strength:80,total_power_import_kwh:12.3,active_power_w:sk.power_on?45.6:0});
 if(q.url=='/api/v1/state'&&q.method=='PUT'){let b='';q.on('data',d=>b+=d).on('end',()=>{const o=JSON.parse(b);if(sk.switch_lock&&o.power_on===false){r.writeHead(400);return r.end('{"error":{"id":201}}')}Object.assign(sk,o);j(o)});return}
 if(q.url=='/api/v1/state')return j(sk);if(q.url=='/lock'){sk.switch_lock=true;return j(sk)}r.writeHead(404);r.end()}).listen(PORT+5);
http.createServer((q,r)=>{r.writeHead(200);r.end(JSON.stringify(q.url=='/api'?{product_type:'HWE-WTR',serial:'ddeeff',firmware_version:'2.03'}:{wifi_ssid:'x',wifi_strength:70,total_liter_m3:123.456,active_liter_lpm:7.2}))}).listen(PORT+6);
