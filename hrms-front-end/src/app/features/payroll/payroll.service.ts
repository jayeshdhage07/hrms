import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Listing, Operation, Page, Saved } from '../../shared/listing';

export interface ComponentRow {
  id: number;
  code: string;
  name: string;
  kind: string;
  taxable: boolean;
  ptIncluded: boolean;
  prorate: boolean;
}
export interface StructureRow {
  id: number;
  name: string;
  detail: string;
}
export interface SalaryRow {
  id: number;
  employeeCode: string;
  name: string;
  effectiveFrom: string;
  effectiveTo: string | null;
  pfMode: string;
  pension: boolean;
  vpf: number;
  esiMode: string;
  lwf: boolean;
  ptExempt: boolean;
  rowVer: string;
}
export interface TaxRow {
  id: number;
  employeeCode: string;
  taxYear: number;
  regime: string;
  savings: number;
  otherDeductions: number;
  exemptions: number;
  previousIncome: number;
  previousTds: number;
  otherIncome: number;
  relief: number;
  annualPt: number;
  futureSalary: number | null;
  status: string;
  reviewNote: string | null;
  rowVer: string;
}
export interface RunRow {
  id: number;
  month: string;
  paymentDate: string;
  state: string;
  revision: number;
  adminCharge: number | null;
  rowVer: string;
  members: number;
  net: number | null;
  isMaker: boolean;
  isPublished: boolean;
  approvedBy: number | null;
  lockedAtUtc: string | null;
}
export interface MemberRow {
  id: number;
  employeeCode: string;
  unexplained: number | null;
  confirmedUnpaid: number | null;
  resolution: string | null;
  arrears: number | null;
  resultId: number | null;
  gross: number | null;
  net: number | null;
  tds: number | null;
  result: string | null;
}
export interface PayslipRow {
  id: number;
  employeeCode: string;
  month: string;
  revision: number;
  net: number;
}
export interface PayDetails {
  Lines: {Category:string; Code:string; Amount:number; SourceMonth:string}[];
  Basis: {PaidDays:number};
  Unpaid:number;
  Tax: {AnnualSalary:number; Taxable:number; AnnualTax:number; Tds:number};
  Postings: {SourceMonth:string; Reference:string|null; Current:{Wages:number; PfBase:number; EsiBase:number; AddBack:number}}[];
}
export type Action = 'calculate'|'withdraw'|'approve'|'lock'|'publish';
export type Register = 'Bank'|'PF'|'ESI'|'PT'|'LWF'|'Form138'|'Form130';
export interface TaxEdit {
  taxYear:number; regime:string; savings:number; otherDeductions:number; exemptions:number; previousIncome:number;
  previousTds:number; otherIncome:number; relief:number; annualPt:number; futureSalary:number|null;
}
export interface SalaryEdit {
  employeeId:number; structureId:number; effectiveFrom:string; effectiveTo:string|null;
  pfMode:string; pension:boolean; vpf:number; esiMode:string; disability:boolean; exemptEmployee:boolean;
  exemptEmployer:boolean; lwf:boolean; ptExempt:boolean;
}
export interface Adjustment {
  employeeId:number; confirmedUnpaid?:number; resolution?:string;
  sourceResultId?:number; amount?:number; reference?:string; recoveryApproved?:boolean;
}
interface Lists {
  components:ComponentRow; structures:StructureRow; salaries:SalaryRow; declarations:TaxRow; runs:RunRow; payslips:PayslipRow;
}

@Injectable({providedIn:'root'})
export class PayrollService {
  private readonly http = inject(HttpClient);
  private readonly base = environment.apiBaseUrl+'/payroll/';
  private list<T>(path:string) {
    return new Listing<T>({Id:'Default'},q=>this.http.get<Page<T>>(this.base+path,
      {params:{pageNumber:q['pageNumber'],pageSize:q['pageSize'],search:q['search']}}));
  }
  page<K extends keyof Lists>(path:K) { return this.list<Lists[K]>(path); }
  members(id:number) { return this.list<MemberRow>('runs/'+id+'/members'); }
  component(edit:Omit<ComponentRow,'id'>) { return this.http.post<Saved>(this.base+'components',edit); }
  structure(name:string,lines:{componentId:number;baseId:number|null;amount:number}[]) {
    return this.http.post<Saved>(this.base+'structures',{name,lines});
  }
  salary(edit:SalaryEdit) { return this.http.post<Saved>(this.base+'salaries',edit); }
  close(row:SalaryRow,effectiveTo:string) {
    return this.http.post<void>(this.base+'salaries/'+row.id+'/close',{rowVer:row.rowVer,effectiveTo});
  }
  declare(edit:TaxEdit,id:number) {
    return this.http.post<Saved>(this.base+'declarations'+(id?'/employee/'+id:''),edit);
  }
  review(row:TaxRow,accept:boolean,note:string) {
    return this.http.post<void>(this.base+'declarations/'+row.id+'/review',{rowVer:row.rowVer,accept,note});
  }
  draft(month:string,paymentDate:string,employees:number[]) {
    return this.http.post<Saved>(this.base+'runs',{month,paymentDate,employees});
  }
  action(run:RunRow,action:Action,reason?:string) {
    return this.http.post<Saved>(this.base+'runs/'+run.id+'/'+action,{rowVer:run.rowVer,reason});
  }
  adjust(run:RunRow,edit:Adjustment) {
    return this.http.post<Saved>(this.base+'runs/'+run.id+'/adjust',{rowVer:run.rowVer,...edit});
  }
  deposit(run:RunRow,edit:{challan:string;deposited:string;amount:number}) {
    return this.http.post<void>(this.base+'runs/'+run.id+'/deposit',edit);
  }
  download(op:Operation,id:number,kind:Register|'Payslip') {
    const path = kind==='Payslip' ? 'payslips/'+id : 'runs/'+id+(kind==='Bank'?'/bank':'/registers/'+kind);
    op.run(this.http.get(this.base+path,{responseType:'blob'}),data=>{
      const a = document.createElement('a');
      a.href=URL.createObjectURL(data);
      a.download=kind+'-'+id+(kind==='Payslip'?'.pdf':'.csv');
      a.click();
      setTimeout(()=>URL.revokeObjectURL(a.href),1000);
    });
  }
}
