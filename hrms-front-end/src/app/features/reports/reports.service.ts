import { HttpClient } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Page, Query } from '../../shared/listing';

export type ReportKind = 'headcount'|'attrition'|'attendance'|'payroll';
export interface ReportRow {
  label:string; department:string|null; asOf:string; opening:number|null; joined:number|null;
  departed:number|null; closing:number|null; attrition:number|null; status:string|null;
  minutesWorked:number|null; leaveDays:number|null; gross:number|null; tds:number|null; net:number|null;
}
export interface Range { fromDate:string; toDate:string; }
@Injectable({providedIn:'root'})
export class ReportsService {
  private readonly http=inject(HttpClient);
  private readonly base=environment.apiBaseUrl+'/reports/';
  list(kind:ReportKind,range:Range,q:Query) {
    return this.http.get<Page<ReportRow>>(this.base+kind,{params:{...q,...range}});
  }
  download(kind:ReportKind,range:Range,search:string) {
    return this.http.get(this.base+kind+'/csv',{params:{...range,search},responseType:'blob'});
  }
}
