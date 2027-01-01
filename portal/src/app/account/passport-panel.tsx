"use client";
import {useState,useEffect} from "react";

export function PassportPanel({photo,notice}:{photo:{name:string;src:string}|null;notice?:string}){

 const [file,setFile]=useState<File|null>(null);
 const [preview,setPreview]=useState("");
 useEffect(()=>{if(!file){setPreview("");return;}const url=URL.createObjectURL(file);setPreview(url);return ()=>URL.revokeObjectURL(url)},[file]);
 return <section className="nw-passport-panel nw-passport-compact"><h2>Passport photograph</h2>
 {photo?<div className="nw-passport-control"><img className="nw-passport" src={photo.src} alt="Applicant passport photograph"/><button className="nw-remove-qualification" type="submit" form="remove-passport">Remove</button></div>:<div className="nw-passport-control"><label className="nw-passport nw-photo-picker"><input name="photo" type="file" accept="image/jpeg,image/png" aria-label="Choose passport photograph" onChange={e=>setFile(e.target.files?.[0]||null)}/>{preview?<img src={preview} alt="Selected photograph"/>:<span><svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="currentColor" strokeWidth="1.5" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>Choose photo</span>}</label><small>JPG or PNG · 3 MB max</small></div>}

 {notice&&<p role="status">{notice==="photo_uploaded"?"Photograph uploaded.":notice==="photo_removed"?"Photograph removed.":"Photograph operation failed."}</p>}
 </section>
}
export function PrintApplication(){
 const [error,setError]=useState("");
 async function print(){
  const source=document.querySelector(".nw-application-sheet");
  if(!source){setError("Application document unavailable.");return;}
  const frame=document.createElement("iframe");
  frame.style.cssText="position:fixed;right:0;bottom:0;width:0;height:0;border:0";
  frame.title="Printable membership application";
  document.body.appendChild(frame);
  const doc=frame.contentDocument,win=frame.contentWindow;
  if(!doc||!win){frame.remove();setError("Unable to prepare printing.");return;}
  try{
   doc.open();doc.write('<!doctype html><html><head><meta charset="utf-8"><title>NIMENA Membership Application</title></head><body></body></html>');doc.close();
   const style=doc.createElement("style");style.textContent=`
   @page{size:A4;margin:15mm}*{box-sizing:border-box}html,body{margin:0;padding:0;color:#111;font:11pt/1.4 Georgia,"Times New Roman",serif}article{display:block;width:100%}header{text-align:center;border-bottom:.5pt solid #09264c;padding-bottom:3mm;margin-bottom:5mm;break-inside:avoid} .nw-letterhead-name{font:italic 600 22pt Vivaldi,"Monotype Corsiva","Brush Script MT",cursive;color:#174b80}.nw-letterhead-division{font:italic 700 11pt "Monotype Corsiva",Georgia,serif;color:#d77b36}.nw-letterhead-nse{font:700 18pt "Old English Text MT",Georgia,serif}.nw-letterhead-center{font-size:10pt}.nw-letterhead-center img{display:block;width:24mm;height:24mm;object-fit:contain;margin:auto}.nw-letterhead-center h3{font:700 14pt "Cooper Black",Georgia,serif;margin:3mm 0}.nw-letterhead-center p{margin:2mm 0}.identity-table{width:100%;border-collapse:collapse;table-layout:fixed;break-inside:avoid;margin-bottom:5mm}.identity-table>tbody>tr>td{vertical-align:top;padding:0;border:0}.identity-table>tbody>tr>td:first-child{width:46mm;padding-right:6mm}.nw-passport{width:40mm;height:50mm;object-fit:contain;border:.5pt solid #aaa}.nw-photo-empty{padding:5mm;text-align:center}.identity-fields{width:100%;border-collapse:collapse;table-layout:fixed}.identity-fields th,.identity-fields td{text-align:left;vertical-align:top;padding:0 0 1.4mm;overflow-wrap:anywhere;border:0}.identity-fields th{width:36%;font-weight:600;padding-right:3mm} .history-fields{margin-left:46mm;width:calc(100% - 46mm);margin-bottom:5mm;break-inside:auto}.history-fields td{white-space:pre-wrap}.history-fields tr{break-inside:avoid}.history-fields th,.history-fields td{padding-bottom:3mm}dl{margin:0}dt{font-weight:600;margin-top:3mm;break-after:avoid}dd{margin:1mm 0 3mm;white-space:pre-wrap;overflow-wrap:anywhere}ul{margin:0;padding:0;list-style:none}li{margin-bottom:2mm}h3{font-size:13pt;font-weight:400;break-after:avoid}.nw-print-background>h3,.nw-declaration>h3,.nw-official>h3{font-weight:700}section{margin-top:5mm} .nw-record-table table{width:100%;border-collapse:collapse;table-layout:fixed;font-size:10pt}.nw-record-table th,.nw-record-table td{border:.5pt solid #aaa;padding:2mm;text-align:left;vertical-align:top;overflow-wrap:anywhere}.nw-record-table th{font-weight:600;background:#eaf0f6;print-color-adjust:exact}thead{display:table-header-group}tr{break-inside:avoid}.nw-declaration,.nw-signatures{break-inside:avoid}.nw-signatures{display:flex;gap:8mm;margin-top:13mm}.nw-signatures>div{flex:1;border-top:.5pt solid #333;padding-top:2mm}.nw-official{border-top:.5pt solid #333;padding-top:3mm}.nw-official-recommendation{border:.5pt solid #aaa;min-height:25mm;padding:3mm;margin-top:5mm}.nw-document-revision{font-size:9pt;margin-top:8mm}
   `;doc.head.appendChild(style);
   const copy=doc.importNode(source,true) as HTMLElement;
   const personal=copy.querySelector(".nw-print-personal");
   const photo=personal?.querySelector(".nw-application-photo-row");
   const details=personal?.querySelector("dl");
   if(!personal||!photo||!details)throw Error("Missing identity block");
   const table=doc.createElement("table");table.className="identity-table";
   const row=table.insertRow();row.insertCell().appendChild(photo);
   const fields=doc.createElement("table");fields.className="identity-fields";
   for(const dt of details.querySelectorAll("dt")){
    const dd=dt.nextElementSibling;if(!dd||dd.tagName!=="DD")continue;
    const tr=fields.insertRow();const th=doc.createElement("th");th.textContent=dt.textContent;tr.appendChild(th);tr.insertCell().textContent=dd.textContent;
   }
   row.insertCell().appendChild(fields);personal.replaceWith(table);
   const history=copy.querySelector(".nw-print-history");
   if(history){
    const historyTable=doc.createElement("table");historyTable.className="identity-fields history-fields";
    for(const dt of history.querySelectorAll("dt")){
     const dd=dt.nextElementSibling;if(!dd||dd.tagName!=="DD")continue;
     const tr=historyTable.insertRow();const th=doc.createElement("th");th.scope="row";th.textContent=dt.textContent;tr.appendChild(th);
     const cell=tr.insertCell();while(dd.firstChild)cell.appendChild(dd.firstChild);
    }
    history.replaceWith(historyTable);
   }
   copy.querySelectorAll("img").forEach(img=>{img.src=new URL(img.getAttribute("src")||"",window.location.href).href});
   doc.body.appendChild(copy);
   await Promise.all(Array.from(doc.images).map(img=>img.decode().catch(()=>{})));
   await doc.fonts.ready;
   win.addEventListener("afterprint",()=>frame.remove(),{once:true});
   win.focus();win.print();
  }catch{frame.remove();setError("Could not prepare the print document. Please retry.");}
 }
 return <><button className="nw-primary" type="button" onClick={print}>Print / Save as PDF</button>{error&&<p role="alert">{error}</p>}</>;
}
