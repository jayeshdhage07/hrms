import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { FormControl, Validators } from '@angular/forms';
import { Observable } from 'rxjs';
import { AuthService } from '../../core/auth/auth.service';
import { Operation, Page, Query } from '../../shared/listing';
import { caption, istDate, pages, show, weekdays } from './pages';
import { CalendarCount, TimeRow, TimeService } from './time.service';

type Change = 'Approve' | 'Reject' | 'Cancel leave' | 'Unlock' | 'Close policy' | 'Lock month' | 'Post accruals';

@Component({
  standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './time-page.component.html', styleUrl: './time-page.component.scss',
})
export class TimePageComponent {
  private readonly api = inject(TimeService);
  private readonly router = inject(Router);
  readonly auth = inject(AuthService);
  private readonly path = inject(ActivatedRoute).snapshot.data['page'];
  readonly config = pages.find(p => p.path === this.path)!;
  readonly group = this.config.path.split('/')[0];
  readonly links = pages.filter(p => p.path.startsWith(this.group + '/'));
  readonly op = new Operation();
  readonly read = new Operation();
  readonly summary = new Operation();
  readonly counts = signal<CalendarCount[]>([]);
  readonly selectedDay = signal('');
  readonly weekdays = weekdays;
  weekday(date: string) { return ((new Date(date.slice(0,10)).getUTCDay() + 6) % 7) + 1; }

  choose(date: string) {
    this.selectedDay.set(date.slice(0,10));
    this.load(1,true);
  }
  readonly month = new FormControl(istDate().slice(0,7), { nonNullable: true, validators: Validators.required });
  readonly search = new FormControl('', { nonNullable: true });
  readonly extra = new FormControl('', { nonNullable: true });
  readonly rows = signal<TimeRow[]>([]);
  readonly page = signal(1);
  readonly total = signal(0);
  readonly size = 20;
  readonly editing = signal<TimeRow | null | undefined>(this.config.path === 'leave/apply' ? null : undefined);
  readonly confirm = signal<{ action: Change; row?: TimeRow; month: string } | null>(null);
  readonly editable = ['shifts','shift-assignments','holiday-calendars','holidays','leave/types'].includes(this.config.resource ?? '');
  readonly labels = caption;

  constructor() { this.load(); }

  load(page = 1, keepDay = false) {
    const resource = this.config.resource;
    if (!resource || this.config.monthly && this.month.invalid) return;
    const params: Query = { search: this.search.value.trim(), pageSize: this.size, pageNumber: page };
    if (this.config.monthly) params['month'] = this.month.value + '-01';
    if (resource === 'leave/calendar') {
      if (page === 1 && !keepDay) {
        this.counts.set([]);
        this.selectedDay.set('');
        this.summary.run(this.api.list('leave/calendar/summary',{...params,pageSize:31}),
          result=>this.counts.set(result.items),true);
      }
      if (this.selectedDay()) params['day'] = this.selectedDay();
    }
    this.rows.set([]);
    this.read.run<Page<TimeRow>>(this.api.list(resource, params), result => {
      this.rows.set(result.items);
      this.total.set(result.total);
      this.page.set(page);
    }, true);
  }

  cell(row: TimeRow, field: string) { return show(field, Object.prototype.hasOwnProperty.call(row,field) ? Reflect.get(row,field) : null); }
  label(field: string) { return this.labels[field] ?? field.replace(/[A-Z]/g, x => ' ' + x.toLowerCase()); }
  canCancel(row: TimeRow) {
    return this.config.path === 'leave/requests' && this.auth.has('Leave.Apply') &&
      'employeeId' in row && row.employeeId === this.auth.profile()?.employeeId &&
      'status' in row && ['Pending','Approved'].includes(row.status);
  }
  canUnlock(row: TimeRow) { return 'payrollUsed' in row && row.isLocked && !row.payrollUsed; }

  open(row: TimeRow | null) {
    this.editing.set(row);
    this.confirm.set(null);
    document.getElementById('time-top')?.focus();
  }

  saved() {
    if (this.config.path === 'leave/apply') {
      void this.router.navigateByUrl('/leave/requests');
      return;
    }
    this.editing.set(undefined);
    this.op.notice.set('Saved successfully.');
    this.load();
  }

  punch(direction: 'in' | 'out') {
    this.op.run(this.api.punch(direction), () => {
      this.op.notice.set(direction === 'in' ? 'Checked in.' : 'Checked out.');
      this.month.setValue(istDate().slice(0,7));
      this.load();
    });
  }

  ask(action: Change, row?: TimeRow) {
    this.editing.set(undefined);
    this.extra.reset();
    this.confirm.set({ action, row, month: this.month.value });
    document.getElementById('time-top')?.focus();
  }

  accept() {
    const command = this.confirm();
    if (!command) return;
    const { row, action, month } = command;
    const value = this.extra.value.trim();
    let task: Observable<unknown>;
    if (action === 'Lock month') task = this.api.attendanceLock({ month: month + '-01' });
    else if (action === 'Post accruals') task = this.api.leaveAccrue({ month: month + '-01' });
    else {
      if (!row || !('rowVer' in row)) return;
      const { id, rowVer } = row;
      const leave = this.group === 'leave';
      switch (action) {
        case 'Approve': task = leave ? this.api.leaveApprove({ rowVer },id) : this.api.attendanceApprove({ rowVer },id); break;
        case 'Reject': task = leave ? this.api.leaveReject({ rowVer },id) : this.api.attendanceReject({ rowVer },id); break;
        case 'Cancel leave': task = this.api.leaveCancel({ rowVer },id); break;
        case 'Unlock': task = this.api.attendanceUnlock({ rowVer, reason: value },id); break;
        case 'Close policy': task = this.api.leaveClose({ rowVer, effectiveTo: value },id); break;
      }
    }
    this.op.run(task, result => {
      this.confirm.set(null);
      this.op.notice.set(result && typeof result === 'object' && 'posted' in result
        ? 'Ledger entries posted · ' + result.posted : 'Change saved.');
      this.load();
    });
  }
}
