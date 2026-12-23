import { ChangeDetectionStrategy, Component, inject, Injector, OnInit, runInInjectionContext, signal } from '@angular/core';
import { FormBuilder, Validators } from '@angular/forms';
import { Observable } from 'rxjs';
import { AuthService } from '../../core/auth/auth.service';
import { Listing, Operation } from '../../shared/listing';
import { Action, MemberRow, PayDetails, PayrollService, Register, RunRow } from './payroll.service';

@Component({
  standalone:false,changeDetection:ChangeDetectionStrategy.OnPush,templateUrl:'./pay-runs.component.html',
  styles:['summary{cursor:pointer;font-weight:600;padding:.7rem 0}details{margin:.4rem 0}.metric{font-size:1.35rem}']
})
export class PayRunsComponent implements OnInit {
  readonly api = inject(PayrollService);
  private readonly injector = inject(Injector);
  readonly auth = inject(AuthService);
  private readonly fb = inject(FormBuilder).nonNullable;
  readonly runs = this.api.page('runs');
  readonly run = signal<RunRow|null>(null);
  readonly members = signal<Listing<MemberRow>|null>(null);
  readonly selection = signal<number[]>([]);
  readonly op = new Operation();
  readonly employee = this.fb.control(0);
  readonly draft = this.fb.group({month:['',Validators.required],paymentDate:['',Validators.required]});
  readonly registers:Register[] = ['PF','ESI','PT','LWF','Form138','Form130'];
  readonly pending = signal<Action|null>(null);
  readonly reason = this.fb.control('');
  readonly deposit = this.fb.group({challan:['',[Validators.required,Validators.maxLength(40)]],
    deposited:['',Validators.required],amount:[0,[Validators.required,Validators.min(.01)]]});
  ngOnInit(){this.runs.load();}
  add(){
    const id = this.employee.value;
    if(id && !this.selection().includes(id)) this.selection.update(ids=>[...ids,id]);
  }
  remove(id:number){ this.selection.update(ids=>ids.filter(x=>x!==id)); }
  create(){
    const d = this.draft.getRawValue();
    if(this.draft.invalid || !this.selection().length || !d.paymentDate.startsWith(d.month)){
      this.op.error.set('Select employees and a payment date in the wage month.'); return;
    }
    this.save(this.api.draft(d.month+'-01',d.paymentDate,this.selection()),true);
  }
  open(run:RunRow|null){
    this.run.set(run);
    this.pending.set(null);
    this.reason.reset();
    this.deposit.reset();
    const members = run ? runInInjectionContext(this.injector,()=>this.api.members(run.id)) : null;
    this.members.set(members);
    members?.load();
  }
  save(request:Observable<unknown>,created=false){
    this.op.run(request,()=>{
      this.op.notice.set('Saved. Select the updated run to continue.');
      if(created){ this.selection.set([]); this.draft.reset(); }
      this.open(null);
      this.runs.load(created?1:this.runs.page());
    });
  }
  act(run:RunRow,action:Action){
    const reason = this.reason.value.trim();
    if(action==='withdraw' && !reason){ this.op.error.set('Enter the reason for withdrawal.');return; }
    this.save(this.api.action(run,action,action==='withdraw'?reason:undefined));
  }
  resolve(run:RunRow,row:MemberRow,value:string,resolution:string){
    if(!value || !resolution.trim() || +value<0 || +value>(row.unexplained??0) || +value%0.5!==0){
      this.op.error.set('Confirm the unpaid units and enter the resolution.');return;
    }
    this.save(this.api.adjust(run,{employeeId:row.id,confirmedUnpaid:+value,resolution}));
  }
  arrears(run:RunRow,row:MemberRow,source:string,amount:string,reference:string,recoveryApproved:boolean){
    if(+source<=0||+amount<=0||!reference.trim()){this.op.error.set('Enter source, amount and authorisation reference.');return;}
    this.save(this.api.adjust(run,{employeeId:row.id,sourceResultId:+source,amount:+amount,reference,recoveryApproved}));
  }
  details(text:string):PayDetails { return JSON.parse(text) as PayDetails; }
}
