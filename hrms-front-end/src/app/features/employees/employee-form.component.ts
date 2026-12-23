import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { FormBuilder, FormControl, Validators } from '@angular/forms';
import { ActivatedRoute, Router } from '@angular/router';
import { Listing, Operation } from '../../shared/listing';
import { AssignmentEdit, Employee, EmployeeService, HistoryEntry } from './employee.service';

@Component({
  standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './employee-form.component.html',
})
export class EmployeeFormComponent {
  private readonly api = inject(EmployeeService);
  private readonly router = inject(Router);
  private readonly route = inject(ActivatedRoute).snapshot;
  readonly history = this.route.data['history'] === true;
  readonly id = Number(this.route.paramMap.get('id'));
  readonly creating = !this.route.paramMap.has('id');
  readonly op = new Operation();
  readonly current = signal<Employee | null>(null);
  readonly list = new Listing<HistoryEntry>({ EffectiveFrom: 'Effective date', DepartmentName: 'Department',
    LocationName: 'Location', DesignationName: 'Designation' }, q => this.api.history(this.id, q), true);
  readonly adding = signal(false);
  private readonly fb = inject(FormBuilder).nonNullable;
  private readonly text = [Validators.required, Validators.pattern(/.*\S.*/)];
  readonly form = this.fb.group({
    employeeCode: ['', this.history ? [] : [...this.text, Validators.maxLength(20)]],
    firstName: ['', this.history ? [] : [...this.text, Validators.maxLength(100)]],
    lastName: ['', this.history ? [] : [...this.text, Validators.maxLength(100)]],
    workEmail: ['', this.history ? [] : [Validators.required, Validators.email, Validators.maxLength(256)]],
    dateOfBirth: ['', this.creating ? Validators.required : []],
    dateOfJoining: ['', this.creating ? Validators.required : []],
    gender: ['', this.creating ? Validators.required : []],
    effectiveFrom: ['', this.history ? Validators.required : []],
    employmentType: ['', Validators.required],
    locationId: new FormControl<number | null>(null, Validators.required),
    departmentId: new FormControl<number | null>(null, Validators.required),
    designationId: new FormControl<number | null>(null, Validators.required),
    managerId: new FormControl<number | null>(null),
  });

  constructor() {
    if (this.history) this.list.load();
    else if (!this.creating) this.op.run(this.api.get(this.id), e => {
      this.current.set(e);
      this.form.patchValue(e);
    });
  }

  save() {
    this.form.markAllAsTouched();
    const v = this.form.getRawValue();
    if (this.form.invalid || !v.locationId || !v.departmentId || !v.designationId) return;
    const old = this.current();
    const assignment: AssignmentEdit = { employmentType: v.employmentType, locationId: v.locationId,
      departmentId: v.departmentId, designationId: v.designationId, managerId: v.managerId, gradeId: old?.gradeId ?? null };
    if (this.history) {
      this.op.run(this.api.addHistory(this.id, { ...assignment, effectiveFrom: v.effectiveFrom }), () => {
        this.form.reset();
        this.adding.set(false);
        this.list.load();
      });
      return;
    }
    if (this.creating && v.dateOfBirth >= v.dateOfJoining) {
      this.op.error.set('Birth date must be earlier than the joining date.');
      return;
    }
    if (old && !v.effectiveFrom && (Object.keys(assignment) as (keyof AssignmentEdit)[])
        .some(k => old[k] !== assignment[k])) {
      this.op.error.set('Enter the effective date of the changed assignment.');
      return;
    }
    this.op.run(this.api.save({ ...assignment, employeeCode: v.employeeCode.trim(), workEmail: v.workEmail,
      firstName: v.firstName.trim(), lastName: v.lastName.trim(), ...(this.creating ?
        { gender: v.gender, dateOfBirth: v.dateOfBirth, dateOfJoining: v.dateOfJoining } :
        { rowVer: old?.rowVer, effectiveFrom: v.effectiveFrom || null }) }, this.id),
      result => void this.router.navigate(['/employees', result.id]));
  }
}
