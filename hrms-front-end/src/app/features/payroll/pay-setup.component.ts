import { ChangeDetectionStrategy, Component, inject, OnInit } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { FormBuilder, Validators } from '@angular/forms';
import { Observable } from 'rxjs';
import { AuthService } from '../../core/auth/auth.service';
import { Operation } from '../../shared/listing';
import { PayrollService, SalaryRow, TaxRow } from './payroll.service';

@Component({
  standalone:false,changeDetection:ChangeDetectionStrategy.OnPush,templateUrl:'./pay-setup.component.html',
  styles:['.fields + .fields, .fields + h3{margin-top:1rem}summary{cursor:pointer}']
})
export class PaySetupComponent implements OnInit {
  readonly auth = inject(AuthService);
  private readonly api = inject(PayrollService);
  private readonly fb = inject(FormBuilder).nonNullable;
  readonly page = inject(ActivatedRoute).snapshot.data['page'] as 'components'|'structures'|'salaries'|'declarations';
  readonly title = {components:'Salary components',structures:'Salary structures',salaries:'Salary assignments',
    declarations:'Tax declarations'}[this.page];
  readonly components = this.api.page('components');
  readonly structures = this.api.page('structures');
  readonly salaries = this.api.page('salaries');
  readonly declarations = this.api.page('declarations');
  readonly op = new Operation();
  readonly name = this.fb.control('',[Validators.required,Validators.maxLength(100)]);
  readonly component = this.fb.group({code:['',[Validators.required,Validators.pattern(/^[A-Za-z][A-Za-z0-9_-]{0,19}$/)]],
    name:this.name,kind:'Wage',taxable:true,ptIncluded:true,prorate:true});
  private id() { return this.fb.control(0,[Validators.required,Validators.min(1)]); }
  private amount() { return this.fb.control(0,[Validators.required,Validators.min(0)]); }
  private formula() {
    return this.fb.group({componentId:this.id(),amount:[0,[Validators.required,Validators.min(.01)]],
      baseId:this.fb.control<number|null>(null,Validators.min(1))});
  }
  readonly lines = this.fb.array([this.formula()]);
  readonly structure = this.fb.group({name:this.name,lines:this.lines});
  readonly salary = this.fb.group({employeeId:this.id(),structureId:this.id(),effectiveFrom:['',Validators.required],
    effectiveTo:'',pfMode:'Capped',pension:true,vpf:this.amount(),esiMode:'Assess',disability:false,
    exemptEmployee:false,exemptEmployer:false,lwf:false,ptExempt:false});
  readonly employee = this.id();
  readonly tax = this.fb.group({taxYear:[2026,[Validators.required,Validators.min(1900),Validators.max(9998)]],
    regime:'New',savings:this.amount(),otherDeductions:this.amount(),exemptions:this.amount(),previousIncome:this.amount(),
    previousTds:this.amount(),otherIncome:this.amount(),relief:this.amount(),annualPt:this.amount(),
    futureSalary:this.fb.control<number|null>(null,Validators.min(0))});
  readonly money = ['previousIncome','previousTds','otherIncome','relief','futureSalary','annualPt','exemptions','savings','otherDeductions'] as const;
  readonly labels = {previousIncome:'Prior salary',previousTds:'Prior TDS',otherIncome:'Other income',relief:'Tax relief',
    futureSalary:'Remaining salary (optional)',annualPt:'Annual PT',exemptions:'Exemptions',savings:'Section 123 savings',otherDeductions:'Other deductions'};
  ngOnInit() {
    this[this.page].load();
    if(this.page==='structures') this.components.load();
    if(this.page==='salaries' && this.auth.has('Payroll.Configure')) this.structures.load();
  }
  add() { this.lines.push(this.formula()); }
  save(request:Observable<unknown>) {
    this.op.run(request,()=>{
      this.op.notice.set('Saved.');
      this[this.page].load();
    });
  }
  submit() {
    switch(this.page){
      case 'components': {
        const data = this.component.getRawValue();
        if(!this.component.valid) return;
        if(data.kind==='Deduction') {data.taxable=false; data.ptIncluded=false;}
        this.save(this.api.component(data)); break;
      }
      case 'structures':
        if(this.structure.valid) this.save(this.api.structure(this.name.value,this.lines.getRawValue()));
        break;
      case 'salaries': {
        const s = this.salary.getRawValue();
        if(this.salary.valid) this.save(this.api.salary({...s,effectiveTo:s.effectiveTo||null}));
        break;
      }
      case 'declarations': {
        const d = this.tax.getRawValue();
        if(d.regime==='New') d.annualPt=d.savings=d.exemptions=d.otherDeductions=0;
        if(this.tax.valid) this.save(this.api.declare(d,this.auth.has('Tax.Review')?this.employee.value:0));
      }
    }
  }
  close(s:SalaryRow,end:string) { if(end) this.save(this.api.close(s,end)); }
  review(t:TaxRow,accept:boolean,note:string) {
    if(note.trim()) this.save(this.api.review(t,accept,note));
    else this.op.error.set('Enter a review note.');
  }
}
