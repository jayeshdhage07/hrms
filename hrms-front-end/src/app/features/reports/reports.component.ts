import { ChangeDetectionStrategy, Component, inject, OnInit, signal } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { FormBuilder, Validators } from '@angular/forms';
import { AuthService } from '../../core/auth/auth.service';
import { Listing, Operation } from '../../shared/listing';
import { istDate } from '../time/pages';
import { ReportsService, ReportKind, ReportRow } from './reports.service';

@Component({
  standalone:false, changeDetection:ChangeDetectionStrategy.OnPush,templateUrl:'./reports.component.html',
  styles:['.subnav{margin-bottom:1.5rem}.subnav a{color:#4e47a7;padding:.55rem;text-decoration:none}.current{font-weight:600;background:#eceaff;border-radius:.5rem}']
})
export class ReportsComponent implements OnInit {
  readonly auth=inject(AuthService);
  private readonly api=inject(ReportsService);
  readonly kind=inject(ActivatedRoute).snapshot.data['page'] as ReportKind;
  readonly links = [
    {name:'headcount',permission:'Report.Workforce'},{name:'attrition',permission:'Report.Workforce'},
    {name:'attendance',permission:'Report.Time'},{name:'payroll',permission:'Report.Payroll'}];
  private readonly today=istDate();
  readonly dates=inject(FormBuilder).nonNullable.group({
    fromDate:[this.today.slice(0,7)+'-01',Validators.required],toDate:[this.today,Validators.required]
  });
  readonly applied=signal(this.dates.getRawValue());
  readonly list=new Listing<ReportRow>({Id:'Default'},q=>this.api.list(this.kind,this.applied(),q));
  readonly op=new Operation();
  ngOnInit(){ this.list.load(); }
  filter(){
    const range=this.dates.getRawValue();
    const days=(Date.parse(range.toDate)-Date.parse(range.fromDate))/86400000;
    if(this.dates.invalid || days<0 || days>365){this.op.error.set('Choose a valid period up to 366 days.');return;}
    this.op.error.set('');
    this.applied.set(range);
    this.list.load();
  }
  download(){
    this.op.run(this.api.download(this.kind,this.applied(),this.list.search.trim()),blob=>{
      const link=document.createElement('a');
      link.href=URL.createObjectURL(blob);
      link.download=this.kind+'-'+this.applied().toDate+'.csv';
      link.click();
      setTimeout(()=>URL.revokeObjectURL(link.href),1000);
    });
  }
}
