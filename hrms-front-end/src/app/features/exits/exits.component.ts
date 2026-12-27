import { ChangeDetectionStrategy, Component, inject, OnInit, signal } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { FormBuilder, Validators } from '@angular/forms';
import { Observable } from 'rxjs';
import { AuthService } from '../../core/auth/auth.service';
import { Listing, Operation, Saved } from '../../shared/listing';
import { istDate } from '../time/pages';
import { ChecklistRow, Decision, ExitAction, ExitPolicyRow, ExitsService, FinalAction, OwnerRow, SeparationRow, Statement } from './exits.service';

@Component({
  standalone:false, changeDetection:ChangeDetectionStrategy.OnPush,templateUrl:'./exits.component.html',
  styles:['.subnav{margin-bottom:1rem} .subnav a{color:#453ea7} .fields+.fields{margin-top:1rem}summary{cursor:pointer;font-weight:600;padding:.7rem 0}td input{min-width:9rem!important}']
})
export class ExitsComponent implements OnInit {
  readonly auth=inject(AuthService);
  private readonly router=inject(Router);
  private readonly route=inject(ActivatedRoute);
  private readonly api=inject(ExitsService);
  private readonly fb=inject(FormBuilder).nonNullable;
  readonly page=this.route.snapshot.data['page'] as string;
  readonly id=Number(this.route.snapshot.paramMap.get('id'));
  readonly today=istDate();
  readonly op=new Operation();
  readonly loading=new Operation();
  readonly reading=new Operation();
  readonly record=signal<SeparationRow|null>(null);
  readonly statement=signal<Statement|null>(null);
  readonly list=new Listing<SeparationRow>({Id:'Default'},q=>this.api.list(q));
  readonly policies=new Listing<ExitPolicyRow>({Id:'Default'},q=>this.api.policies(q));
  readonly owners=new Listing<OwnerRow>({Id:'Default'},q=>this.api.owners(this.id,q));
  readonly tasks=new Listing<ChecklistRow>({Id:'Default'},q=>this.api.checklist(this.id,q));
  readonly proposed=this.fb.control('',Validators.required);
  readonly employee=this.fb.control(0,Validators.min(1));
  readonly requestDate=this.fb.control(this.today,Validators.required);
  readonly note=this.fb.control('',Validators.maxLength(300));
  readonly end=this.fb.control('',Validators.required);
  readonly recovery=this.money();
  readonly policy=this.fb.group({employmentType:'Permanent',effectiveFrom:['',Validators.required],
    noticeDays:[30,[Validators.required,Validators.min(0),Validators.max(3650)]],
    earnedLeaveId:[0,[Validators.required,Validators.min(1)]],divisor:[0,[Validators.required,Validators.min(.01)]]});
  readonly items=this.fb.array(['Reporting Manager','HR','IT','Administration','Finance'].map(name=>this.item(name)));
  readonly final=this.fb.group({salaryPaid:this.money(),leaveWage:this.money(),gratuityWage:this.money(),
    advances:this.money(),loans:this.money(),assets:this.money(),taxWithheld:this.money(),
    authority:['',[Validators.required,Validators.maxLength(100)]],verifiedService:[false,Validators.requiredTrue]});
  readonly values=['salaryPaid','leaveWage','gratuityWage','advances','loans','assets','taxWithheld'] as const;
  readonly labels={salaryPaid:'Regular net already paid',leaveWage:'Monthly leave wage',gratuityWage:'Last monthly gratuity wage',
    advances:'Advances',loans:'Loans',assets:'Asset recovery',taxWithheld:'Additional tax withheld'};
  readonly confirm=signal<FinalAction|null>(null);

  private money(){return this.fb.control(0,[Validators.required,Validators.min(0)]);}
  private item(name:string){return this.fb.group({name:[name,[Validators.required,Validators.maxLength(150)]],
    assignedUserId:[0,[Validators.min(1),Validators.required]]});}
  add(){this.items.push(this.item(''));}
  ngOnInit(){
    if(this.page==='policies') this.policies.load();
    else if(this.id) this.load();
    else if(!this.page) this.list.load();
  }
  load(){
    this.confirm.set(null);
    this.record.set(null);
    this.statement.set(null);
    this.loading.run(this.api.get(this.id),r=>{
      this.record.set(r);
      this.end.setValue(r.proposed?.slice(0,10)??'');
      this.note.reset();
      if(r.stage==='Notice'||r.stage==='Closed') this.tasks.load();
      if(this.auth.has('Exit.Manage') && (r.stage==='Submitted'||r.stage==='Notice')) this.owners.load();
      if(r.settlementId && this.auth.has('Settlement.Read') && (r.settlementStage==='Published'||this.auth.has('Payroll.Read'))){
        this.reading.run(this.api.read(r.settlementId),s=>this.statement.set(s),true);
      }
    },true);
  }
  submit(onBehalf:boolean){
    if(this.proposed.invalid || onBehalf && (this.employee.invalid||this.requestDate.invalid)) return;
    const request=onBehalf?this.api.submit(this.proposed.value,this.employee.value,this.requestDate.value)
      :this.api.submit(this.proposed.value);
    this.op.run(request,s=>void this.router.navigate(['/exits',s.id]));
  }
  savePolicy(){
    if(this.policy.valid) this.op.run(this.api.createPolicy(this.policy.getRawValue()),()=>{
      this.op.notice.set('Policy saved.');this.policies.load();
    });
  }
  private save(request:Observable<Saved>){
    this.op.run(request,()=>{this.op.notice.set('Saved.');this.load();});
  }
  change(r:SeparationRow,action:ExitAction,edit:Decision={}){
    if(action==='clearances' && (!edit.name?.trim() || !edit.assignedUserId)){
      this.op.error.set('Enter a responsibility and select an eligible owner.');return;
    }
    this.save(this.api.decide(r,action,edit));
  }
  itemAction(r:SeparationRow,item:ChecklistRow,action:'complete'|'assign',edit:Decision){
    if(action==='assign' && !edit.assignedUserId){
      this.op.error.set('Select an eligible owner.');return;
    }
    this.change(r,`clearances/${item.id}/${action}`,edit);
  }
  accept(r:SeparationRow){
    if(!this.items.valid||!this.end.valid||!this.recovery.valid||this.end.value<r.requestDate.slice(0,10)||
      (this.recovery.value>0&&(!this.note.value.trim()||this.end.value>=(r.noticeEnd??'').slice(0,10)))){
      this.op.error.set('Check dates, clearance owners and HR authority for a notice shortfall.');return;
    }
    this.change(r,'accept',{lastDay:this.end.value,recovery:this.recovery.value,note:this.note.value,owners:this.items.getRawValue()});
  }
  calculate(r:SeparationRow){
    if(this.final.valid && this.final.controls.gratuityWage.value>0) this.save(this.api.calculate(r,this.final.getRawValue()));
    else this.op.error.set('Confirm eligibility and enter verified wages and evidence.');
  }
  act(s:Statement,action:FinalAction){this.save(this.api.act(s,action));}
  pdf(id:number){
    this.op.run(this.api.download(id),blob=>{
      const a=document.createElement('a');
      a.href=URL.createObjectURL(blob);a.download='settlement-'+id+'.pdf';a.click();
      setTimeout(()=>URL.revokeObjectURL(a.href),1000);
    });
  }
}
