import { ChangeDetectionStrategy, Component, inject } from '@angular/core';
import { FormControl } from '@angular/forms';
import { EmployeeService, Employee } from './employee.service';
import { Listing, Query } from '../../shared/listing';

@Component({
  standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <div class="heading-row">
      <div><p class="eyebrow">People</p><h1>Employees</h1></div>
      <a *hasPermission="'Employee.Create'" matButton="filled" routerLink="/employees/new">Add employee</a>
    </div>
    <section class="panel workspace">
      <details *hasPermission="'Org.Read'">
        <summary>Filter by organisation</summary>
        <div class="fields">
          <hr-picker label="Location" kind="locations" [control]="locationId" empty="All locations"/>
          <hr-picker label="Department" kind="departments" [control]="departmentId" empty="All departments"/>
          <hr-picker label="Designation" kind="designations" [control]="designationId" empty="All designations"/>
        </div>
        <button matButton (click)="apply()">Apply filters</button>
        <button matButton (click)="clear()">Clear</button>
      </details>
      <hr-list [list]="list">
        @if (list.rows().length) {
          <table><thead><tr><th>Employee</th><th>Code</th><th>Designation</th><th>Department</th><th>Location</th><th>Joined</th></tr></thead>
            <tbody>@for (row of list.rows(); track row.employeeId) {
              <tr>
                <td><a [routerLink]="['/employees',row.employeeId]">{{row.firstName}} {{row.lastName}}</a></td>
                <td>{{row.employeeCode}}</td><td>{{row.designationName}}</td><td>{{row.departmentName}}</td>
                <td>{{row.locationName}}</td><td>{{row.dateOfJoining | date:'dd MMM y'}}</td>
              </tr>
            }</tbody>
          </table>
        }
      </hr-list>
    </section>`,
  styles: ['details { margin-bottom:1rem } summary { cursor:pointer; color:#5046c6; margin-bottom:1rem }'],
})
export class DirectoryComponent {
  private readonly api = inject(EmployeeService);
  readonly locationId = new FormControl<number | null>(null);
  readonly departmentId = new FormControl<number | null>(null);
  readonly designationId = new FormControl<number | null>(null);
  private filters: Query = {};
  readonly list = new Listing<Employee>({ EmployeeCode: 'Employee code', Name: 'Name', DepartmentName: 'Department',
    DesignationName: 'Designation', LocationName: 'Location', DateOfJoining: 'Joining date' },
    query => this.api.list({ ...query, ...this.filters }));
  constructor() { this.list.load(); }
  apply() {
    this.filters = {};
    for (const key of ['locationId', 'departmentId', 'designationId'] as const) {
      const id = this[key].value;
      if (id) this.filters[key] = id;
    }
    this.list.load();
  }
  clear() {
    this.locationId.reset();
    this.departmentId.reset();
    this.designationId.reset();
    this.apply();
  }
}
