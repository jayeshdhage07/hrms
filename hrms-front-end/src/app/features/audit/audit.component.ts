import { ChangeDetectionStrategy, Component, inject, OnInit, signal } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { FormBuilder } from '@angular/forms';
import { Listing, Operation, Query } from '../../shared/listing';
import { AuditEvent, AuditService } from './audit.service';

@Component({
  standalone:false, changeDetection:ChangeDetectionStrategy.OnPush,
  template:`
    <div class="heading-row"><div><p class="eyebrow">Administration · read only</p><h1>Audit log</h1></div></div>
    <section class="panel workspace">
      <hr-status [operation]="op"/>
      @if(id){
        <a routerLink="/audit/events">All events</a>
        @if(event();as e){
          <h2>Event #{{e.id}} · {{e.action}}</h2>
          <dl class="fields">
            <div><dt>Time · IST</dt><dd>{{e.occurredAtUtc+'Z'|date:'medium':'+0530'}}</dd></div>
            <div><dt>Account</dt><dd>{{e.userId??'System'}}</dd></div>
            <div><dt>Entity</dt><dd>{{e.entityName}}</dd></div>
            <div><dt>Record</dt><dd>{{e.entityId??'—'}}</dd></div>
          </dl>
        }
      }@else{
        <form [formGroup]="filters" (ngSubmit)="apply()" class="fields">
          <label>From<input type="date" formControlName="fromDate"></label>
          <label>Through<input type="date" formControlName="toDate"></label>
          <label>Account ID<input type="number" min="0" formControlName="userId"></label>
          <button matButton="outlined">Apply filters</button>
        </form>
        <p>Dates and times are shown in IST. Event data excludes sensitive request details.</p>
        <hr-pay-list [list]="list" label="Action, entity or record number">
          <table><thead><tr><th>Event</th><th>Time</th><th>Account</th><th>Action</th><th>Entity</th><th>Record</th></tr></thead>
            <tbody>@for(e of list.rows();track e.id){
              <tr><td><a [routerLink]="['/audit/events',e.id]">#{{e.id}}</a></td><td>{{e.occurredAtUtc+'Z'|date:'medium':'+0530'}}</td>
              <td>{{e.userId??'System'}}</td><td>{{e.action}}</td><td>{{e.entityName}}</td><td>{{e.entityId??'—'}}</td></tr>
            }</tbody>
          </table>
        </hr-pay-list>
      }
    </section>`
})
export class AuditComponent implements OnInit {
  private readonly api=inject(AuditService);
  readonly op=new Operation();
  readonly id=Number(inject(ActivatedRoute).snapshot.paramMap.get('id'));
  readonly event=signal<AuditEvent|null>(null);
  readonly filters=inject(FormBuilder).group({fromDate:'',toDate:'',userId:null as number|null});
  private applied:Query={};
  readonly list=new Listing<AuditEvent>({Id:'Default'},q=>this.api.list({...q,...this.applied}));
  ngOnInit(){ if(this.id) this.op.run(this.api.get(this.id),e=>this.event.set(e)); else this.list.load(); }
  apply(){
    const {fromDate,toDate,userId}=this.filters.getRawValue();
    if(this.filters.invalid||fromDate&&toDate&&fromDate>toDate){this.op.error.set('Check dates and account ID.');return;}
    this.op.error.set('');
    this.applied={...(fromDate?{fromDate}:{}),...(toDate?{toDate}:{}),...(userId!==null?{userId}:{})};
    this.list.load();
  }
}
