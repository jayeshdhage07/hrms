import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Page, Query, Saved } from '../../shared/listing';
import { EmploymentType, ExitStage, SettlementStage } from '../../shared/enums';

export interface SeparationRow {
  id: number;
  employeeId: number;
  employeeCode: string;
  requestDate: string;
  proposed: string | null;
  lastDay: string | null;
  noticeDays: number | null;
  noticeEnd: string | null;
  stage: ExitStage;
  pending: number;
  settlementId: number | null;
  settlementStage: SettlementStage | null;
  isSelf: boolean;
  rowVer: string;
}
export interface ChecklistRow {
  id: number;
  name: string;
  assignedUserId: number;
  assignedToMe: boolean;
  completedAtUtc: string | null;
  remarks: string | null;
}
export interface OwnerRow {
  id: number;
  name: string;
}
export interface ExitPolicyRow {
  id: number;
  employmentType: EmploymentType;
  effectiveFrom: string;
  noticeDays: number;
  earnedLeave: string | null;
  divisor: number | null;
}
export interface Decision {
  lastDay?:string; note?:string; recovery?:number; assignedUserId?:number; name?:string;
  owners?:{name:string;assignedUserId:number}[];
}
export interface SettlementEdit {
  salaryPaid:number; leaveWage:number; gratuityWage:number; advances:number; loans:number;
  assets:number; taxWithheld:number; authority:string; verifiedService:boolean;
}
export interface Statement extends Saved {
  isMaker:boolean; stage:SettlementStage;
  result:Omit<SettlementEdit,'verifiedService'> & {employeeCode:string; lastDay:string; payrollRunId:number;
    resultId:number; salaryNet:number; salaryOutstanding:number; leaveDays:number; encashment:number;
    serviceYears:number; gratuity:number; noticeRecovery:number; net:number; totalDue:number; leaveDivisor:number};
}
export type ExitAction='withdraw'|'accept'|'reject'|'close'|'clearances'|`clearances/${number}/${'assign'|'complete'}`;
export type FinalAction='approve'|'withdraw'|'publish';

@Injectable({providedIn:'root'})
export class ExitsService {
  private readonly http=inject(HttpClient);
  private readonly root=environment.apiBaseUrl+'/';
  private readonly base=this.root+'exits';
  private readonly final=this.root+'settlements/';
  list(params:Query){return this.http.get<Page<SeparationRow>>(this.base,{params});}
  get(id:number){return this.http.get<SeparationRow>(this.base+'/'+id);}
  checklist(id:number,params:Query){return this.http.get<Page<ChecklistRow>>(this.base+'/'+id+'/clearances',{params});}
  owners(id:number,params:Query){return this.http.get<Page<OwnerRow>>(this.base+'/'+id+'/owners',{params});}
  policies(params:Query){return this.http.get<Page<ExitPolicyRow>>(this.base+'/policies',{params});}
  createPolicy(edit:{employmentType:string;effectiveFrom:string;noticeDays:number;earnedLeaveId:number;divisor:number}){
    return this.http.post<Saved>(this.base+'/policies',edit);
  }
  submit(proposed:string,employeeId?:number,requestDate?:string){
    const url=employeeId?this.root+'employees/'+employeeId+'/exits':this.base;
    return this.http.post<Saved>(url,{proposed,requestDate});
  }
  decide(r:SeparationRow,action:ExitAction,edit:Decision){
    return this.http.post<Saved>(this.base+'/'+r.id+'/'+action,{...edit,rowVer:r.rowVer});
  }
  calculate(r:SeparationRow,edit:SettlementEdit){
    return this.http.post<Saved>(this.base+'/'+r.id+'/settlements',{...edit,rowVer:r.rowVer});
  }
  read(id:number){return this.http.get<Statement>(this.final+id);}
  act(s:Statement,action:FinalAction){
    return this.http.post<Saved>(this.final+s.id+'/'+action,{rowVer:s.rowVer});
  }
  download(id:number){return this.http.get(this.final+id+'/statement',{responseType:'blob'});}
}
