import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { environment } from '../../../environments/environment';
import { Page, Query } from '../../shared/listing';

export interface AuditEvent {
  id:number; occurredAtUtc:string; userId:number|null; action:string; entityName:string; entityId:number|null;
}
@Injectable({providedIn:'root'})
export class AuditService {
  private readonly http=inject(HttpClient);
  private readonly base=environment.apiBaseUrl+'/audit/events';
  list(params:Query){return this.http.get<Page<AuditEvent>>(this.base,{params});}
  get(id:number){return this.http.get<AuditEvent>(this.base+'/'+id);}
}
