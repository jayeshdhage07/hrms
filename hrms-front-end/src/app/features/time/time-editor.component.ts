import { ChangeDetectionStrategy, Component, inject, input, OnChanges, output, signal } from '@angular/core';
import { FormBuilder } from '@angular/forms';
import { Observable } from 'rxjs';
import { Operation } from '../../shared/listing';
import { TimeRow, TimeService } from './time.service';
import { weekdays } from './pages';

@Component({
  standalone: false, selector: 'hr-time-editor', changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './time-editor.component.html',
})
export class TimeEditorComponent implements OnChanges {
  readonly kind = input.required<string>();
  readonly row = input.required<TimeRow | null>();
  readonly action = input.required<string>();
  readonly saved = output<void>();
  readonly dismiss = output<void>();
  readonly op = new Operation();
  readonly api = inject(TimeService);
  readonly days = weekdays;
  readonly mask = signal(0);
  readonly selected = signal('');
  readonly form = inject(FormBuilder).nonNullable.group({
    code:'', name:'', isActive:true, isPaid:false, startTime:'', endTime:'', endsNextDay:false,
    employeeId:0, shiftId:0, locationId:0, holidayCalendarId:0, holidayDate:'', effectiveFrom:'', effectiveTo:'',
    workDate:'', inLocal:'', outLocal:'', reason:'', leaveTypeId:0, fromDate:'', toDate:'', portion:'Full',
    yearStartMonth:0, frequency:'', annualDays:0, prorate:false, eligibilityDays:0, carryLimit:0,
    allowHalf:false, sandwich:false, negativeLimit:0, minDays:0, maxDays:0, entryDate:'', amount:0,
  });
  readonly c = this.form.controls;
  readonly numeric = [
    ['yearStartMonth','First month of leave year (1–12)'], ['annualDays','Annual entitlement (days)'],
    ['eligibilityDays','Waiting period (days)'], ['carryLimit','Carry-forward cap (days)'],
    ['negativeLimit','Allowed negative balance (days)'], ['minDays','Minimum request (days)'],
    ['maxDays','Maximum request (days)']
  ] as const;
  ngOnChanges() {
    this.form.reset();
    this.mask.set(0);
    this.selected.set('');
    this.op.error.set('');
    const r = this.row();
    if (!r) return;
    if ('effectiveFrom' in r) this.form.patchValue({ effectiveFrom:r.effectiveFrom.slice(0,10), effectiveTo:r.effectiveTo?.slice(0,10) ?? '' });
    if ('isActive' in r) this.form.patchValue({ isActive:r.isActive, name:r.name });
    if ('code' in r) this.c.code.setValue(r.code);
    if ('isPaid' in r) this.c.isPaid.setValue(r.isPaid);
    if ('shiftId' in r) {
      this.selected.set(r.employeeCode);
      this.form.patchValue({employeeId:r.employeeId,shiftId:r.shiftId});
    }
    if ('startTime' in r) {
      this.form.patchValue({startTime:r.startTime.slice(0,5),endTime:r.endTime.slice(0,5),endsNextDay:r.endsNextDay});
      this.mask.set(r.weeklyOffMask ?? 0);
    }
    if ('locationId' in r) this.c.locationId.setValue(r.locationId);
    if ('holidayDate' in r) this.form.patchValue({holidayDate:r.holidayDate.slice(0,10),holidayCalendarId:r.holidayCalendarId});
  }

  off(index: number) { return !!(this.mask() & (1 << index)); }
  toggle(index: number) { this.mask.update(v=>v ^ (1 << index)); }

  submit() {
    const row = this.row();
    const existing = row && 'rowVer' in row ? row : null;
    const id = existing?.id;
    const v = this.form.getRawValue();
    const active = { isActive:v.isActive,rowVer:existing?.rowVer };
    const dates = {effectiveFrom:v.effectiveFrom, effectiveTo:v.effectiveTo || null};
    const name = v.name.trim(), code = v.code.trim(), reason = v.reason.trim();
    const invalid = (message:string) => this.op.error.set(message);
    if (this.form.invalid) return invalid('Check the required fields and limits.');
    if (v.effectiveTo && v.effectiveTo < v.effectiveFrom) return invalid('End date must follow the start date.');
    let task: Observable<unknown>;
    switch (this.kind()) {
      case 'organisation/shifts':
        if (!code || !name || (v.endsNextDay ? v.startTime <= v.endTime : v.startTime >= v.endTime))
          return invalid('Check the shift name, times and overnight setting.');
        task = this.api.shiftShift({code,name,...active,startTime:v.startTime+':00',endTime:v.endTime+':00',
          endsNextDay:v.endsNextDay,weeklyOffMask:this.mask()},id);
        break;
      case 'organisation/assignments':
        if (!v.employeeId || !v.shiftId) return invalid('Select an employee and shift.');
        task = this.api.shiftAssignment({...active,...dates,employeeId:v.employeeId,shiftId:v.shiftId},id);
        break;
      case 'holidays/':
        if (!name || !v.locationId) return invalid('Enter a name and choose a location.');
        task = this.api.holidayCalendar({...active,...dates,locationId:v.locationId,name},id);
        break;
      case 'holidays/dates':
        if (!name || !v.holidayCalendarId) return invalid('Enter a name and choose a calendar.');
        task = this.api.holidayHoliday({...active,holidayCalendarId:v.holidayCalendarId,holidayDate:v.holidayDate,name},id);
        break;
      case 'attendance/regularisations':
        if (!reason || v.inLocal.slice(0,10)!==v.workDate || v.inLocal>=v.outLocal)
          return invalid('Check the work date, time order and reason.');
        task = this.api.attendanceCorrect({ workDate:v.workDate,inLocal:v.inLocal,outLocal:v.outLocal,reason });
        break;
      case 'leave/requests':
      case 'leave/apply':
        if (!v.leaveTypeId || !reason || v.toDate<v.fromDate || (v.portion!=='Full' && v.fromDate!==v.toDate))
          return invalid('Select the leave type and valid dates. Half days require a single date and a reason.');
        task = this.api.leaveApply({leaveTypeId:v.leaveTypeId,fromDate:v.fromDate,toDate:v.toDate,portion:v.portion,reason});
        break;
      case 'leave/types':
        if (!code || !name) return invalid('Enter a name and code.');
        task = this.api.leaveType({...active,code,name,isPaid:v.isPaid},id);
        break;
      case 'leave/ledger':
        if (!v.employeeId || !v.leaveTypeId || !reason || !v.amount) return invalid('Select the employee and type and enter a non-zero amount and a reason.');
        task = this.api.leaveAdjust({ employeeId:v.employeeId,leaveTypeId:v.leaveTypeId,entryDate:v.entryDate,amount:v.amount,reason });
        break;
      case 'leave/policies':
        if (!v.locationId || !v.leaveTypeId || !v.frequency || !Number.isInteger(v.yearStartMonth) ||
            v.yearStartMonth<1 || v.yearStartMonth>12 || v.minDays<=0 || v.maxDays<v.minDays || !Number.isInteger(v.eligibilityDays))
          return invalid('Choose a location, type and frequency. Check the start month, waiting period and duration limits.');
        task = this.api.leavePolicy({...dates, locationId:v.locationId,leaveTypeId:v.leaveTypeId,
          yearStartMonth:v.yearStartMonth,frequency:v.frequency,annualDays:v.annualDays,prorate:v.prorate,
          eligibilityDays:v.eligibilityDays,carryLimit:v.carryLimit,allowHalf:v.allowHalf,sandwich:v.sandwich,
          negativeLimit:v.negativeLimit,minDays:v.minDays,maxDays:v.maxDays});
        break;
      default: return;
    }
    this.op.run(task,()=>this.saved.emit());
  }
}
