import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { environment } from '../../../environments/environment';

export interface Metric {label:string; value:number|null; link:string; unit:string; series:string}
@Injectable({providedIn:'root'})
export class DashboardService {
  private readonly http = inject(HttpClient);
  cards() { return this.http.get<Metric[]>(environment.apiBaseUrl+'/dashboard'); }
}
