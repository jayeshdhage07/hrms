import { ChangeDetectionStrategy, Component, inject, OnInit } from '@angular/core';
import { PayrollService } from '../payroll/payroll.service';
import { Operation } from '../../shared/listing';

@Component({
  standalone:false, changeDetection:ChangeDetectionStrategy.OnPush,
  template:`
    <div class="heading-row"><div><p class="eyebrow">Released documents</p><h1>Payslips</h1></div></div>
    <section class="panel workspace">
      <hr-status [operation]="op"/>
      <hr-pay-list [list]="list">
        <table><thead><tr><th>Month</th><th>Employee</th><th>Net pay</th><th>Document</th></tr></thead>
          <tbody>@for(s of list.rows();track s.id){
            <tr><td>{{s.month | date:'MMMM yyyy'}}</td><td>{{s.employeeCode}}</td>
            <td>{{s.net | currency:'INR'}}</td><td>
              <button matButton="outlined" (click)="api.download(op,s.id,'Payslip')">Download PDF · v{{s.revision}}</button>
            </td></tr>
          }</tbody></table>
      </hr-pay-list>
    </section>`
})
export class PayslipsComponent implements OnInit {
  readonly api = inject(PayrollService);
  readonly list = this.api.page('payslips');
  readonly op = new Operation();
  ngOnInit() { this.list.load(); }
}
