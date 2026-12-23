import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { EmployeeService, Employee } from './employee.service';
import { Operation } from '../../shared/listing';
import { AuthService } from '../../core/auth/auth.service';

@Component({
  standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <a routerLink="/employees">← Employees</a>
    <hr-status [operation]="op" />
    @if (record(); as e) {
      <div class="heading-row">
        <div><h1>{{e.firstName}} {{e.lastName}}</h1>{{e.employeeCode}} · {{e.designationName}}</div>
        @if (auth.canAccess('Employee.Write', e)) {
          <a matButton="outlined" [routerLink]="['/employees',e.employeeId,'edit']">Edit employee</a>
        }
      </div>
      <section class="panel workspace">
        <h2>Current assignment</h2>
        <dl class="fields">
          <div><dt>Department</dt><dd>{{e.departmentName}}</dd></div>
          <div><dt>Location</dt><dd>{{e.locationName}}</dd></div>
          <div><dt>Reports to</dt><dd>{{e.managerName || (e.managerId ? 'Restricted' : 'Unassigned')}}</dd></div>
          <div><dt>Work email</dt><dd>{{e.workEmail}}</dd></div>
          <div><dt>Employment type</dt><dd>{{e.employmentType}}</dd></div>
          <div><dt>Joining date</dt><dd>{{e.dateOfJoining | date:'dd MMM y'}}</dd></div>
        </dl>
        <nav class="actions" aria-label="Employee details">
          @if (auth.canAccess('History.Read', e)) {
            <a matButton [routerLink]="['/employees',e.employeeId,'history']">Employment history</a>
          }
          @if (auth.canAccess('Identity.Read', e)) {
            @for (tab of ['identity','statutory','bank']; track tab) {
              <a matButton [routerLink]="['/employees',e.employeeId,tab]">{{tab | titlecase}}</a>
            }
          }
          @if (auth.canAccess('Document.Read', e)) {
            <a matButton [routerLink]="['/documents/employee',e.employeeId]">Documents</a>
          }
        </nav>
      </section>
      @if (auth.canAccess('Employee.Write', e)) {
      <section class="workspace panel">
        @if (!confirm()) {
          <button matButton class="warn" (click)="confirm.set(true)">Retire employee</button>
        } @else {
          <p>Remove this employee from the directory and retain their history?</p>
          <button matButton class="warn" [disabled]="op.busy()" (click)="retire(e)">Confirm retirement</button>
          <button matButton (click)="confirm.set(false)">Cancel</button>
        }
      </section>
      }
    }`,
})
export class ProfileComponent {
  readonly auth = inject(AuthService);
  private readonly api = inject(EmployeeService);
  private readonly router = inject(Router);
  readonly record = signal<Employee | null>(null);
  readonly confirm = signal(false);
  readonly op = new Operation();
  constructor() {
    const id = inject(ActivatedRoute).snapshot.paramMap.get('id');
    this.op.run(this.api.get(id ? Number(id) : 'me'), e => this.record.set(e));
  }
  retire(e: Employee) { this.op.run(this.api.retire(e), () => void this.router.navigateByUrl('/employees')); }
}
