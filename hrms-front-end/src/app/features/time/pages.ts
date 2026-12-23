import { Resource } from './time.service';

export interface TimePage {
  path: string;
  title: string;
  permission: string;
  resource: Resource | null;
  write: string | null;
  action: string | null;
  hint: string;
  fields: string[];
  monthly: boolean;
}

export const pages: TimePage[] = [
  { path: 'organisation/shifts', title: 'Shifts', permission: 'Org.Read', resource: 'shifts',
    write: 'Org.Manage', action: 'Add shift', hint: 'Set local working hours and select weekly days off.',
    fields: 'code name startTime endTime endsNextDay weeklyOffMask isActive'.split(' '), monthly: false },
  { path: 'organisation/assignments', title: 'Shift assignments', permission: 'Org.Manage', resource: 'shift-assignments',
    write: 'Org.Manage', action: 'Assign shift', hint: 'End the existing assignment before a new schedule starts.',
    fields: 'employeeCode name effectiveFrom effectiveTo isActive'.split(' '), monthly: false },
  { path: 'holidays/', title: 'Holiday calendars', permission: 'Holiday.Read', resource: 'holiday-calendars',
    write: 'Holiday.Manage', action: 'Add calendar', hint: 'Manage date ranges for each location.',
    fields: 'locationName name effectiveFrom effectiveTo isActive'.split(' '), monthly: false },
  { path: 'holidays/dates', title: 'Holiday dates', permission: 'Holiday.Read', resource: 'holidays',
    write: 'Holiday.Manage', action: 'Add holiday', hint: 'Holidays follow the location assigned on each working date.',
    fields: 'holidayDate locationName name isActive'.split(' '), monthly: false },
  { path: 'attendance/days', title: 'Attendance', permission: 'Attendance.Read', resource: 'attendance/days',
    write: null, action: null, hint: 'Review daily hours and exceptions. All times are shown in IST.',
    fields: 'workDate employeeCode shiftName inUtc outUtc workedMinutes leaveDays status isLocked'.split(' '), monthly: true },
  { path: 'attendance/punch', title: 'Time clock', permission: 'Attendance.Punch', resource: 'attendance/punches',
    write: null, action: null, hint: 'Check in and out for yourself. Your punch uses the server clock.',
    fields: 'employeeCode workDate atUtc direction source deviceId'.split(' '), monthly: true },
  { path: 'attendance/regularisations', title: 'Regularisation', permission: 'Attendance.Read', resource: 'attendance/regularisations',
    write: 'Attendance.Request', action: 'Request correction', hint: 'Submit corrected times in IST for a missing or incorrect punch.',
    fields: 'employeeCode workDate inUtc outUtc reason status'.split(' '), monthly: false },
  { path: 'attendance/approvals', title: 'Attendance approvals', permission: 'Attendance.Approve', resource: 'attendance/approvals',
    write: null, action: null, hint: 'Review the corrected times before approving a change.',
    fields: 'employeeCode workDate inUtc outUtc reason status'.split(' '), monthly: false },
  { path: 'attendance/imports', title: 'Biometric import', permission: 'Attendance.Manage', resource: null,
    write: null, action: null, hint: 'Map the columns in your CSV file, preview the results and import valid punches.',
    fields: ''.split(' '), monthly: false },
  { path: 'attendance/locks', title: 'Month locks', permission: 'Attendance.Manage', resource: 'attendance/locks',
    write: null, action: null, hint: 'Resolve missing punches, source conflicts and pending requests before closing a completed month.',
    fields: 'monthStart isLocked payrollUsed unlockReason'.split(' '), monthly: false },
  { path: 'leave/balances', title: 'Leave balances', permission: 'Leave.Read', resource: 'leave/balances',
    write: null, action: null, hint: 'Balances at month end. Available days include pending reservations.',
    fields: 'employeeCode name balance available'.split(' '), monthly: true },
  { path: 'leave/ledger', title: 'Leave ledger', permission: 'Leave.Read', resource: 'leave/ledger',
    write: 'Leave.Manage', action: 'Adjust balance', hint: 'Review credits, debits and reversals for the selected month.',
    fields: 'entryDate employeeCode name kind amount reason'.split(' '), monthly: true },
  { path: 'leave/requests', title: 'Leave requests', permission: 'Leave.Read', resource: 'leave/requests',
    write: 'Leave.Apply', action: 'Apply for leave', hint: 'View requests and cancel your own pending or approved leave.',
    fields: 'employeeCode name fromDate toDate portion units status reason'.split(' '), monthly: false },
  { path: 'leave/apply', title: 'Apply for leave', permission: 'Leave.Apply', resource: null,
    write: 'Leave.Apply', action: 'Submit request', hint: 'Choose a single date for a morning or afternoon request.',
    fields: ''.split(' '), monthly: false },
  { path: 'leave/approvals', title: 'Leave approvals', permission: 'Leave.Approve', resource: 'leave/approvals',
    write: null, action: null, hint: 'Review pending requests in your approval scope.',
    fields: 'employeeCode name fromDate toDate portion units reason'.split(' '), monthly: false },
  { path: 'leave/calendar', title: 'Team calendar', permission: 'Leave.Calendar', resource: 'leave/calendar',
    write: null, action: null, hint: 'Daily availability for your permitted employees. Leave reasons stay private.',
    fields: 'workDate employeeCode firstName lastName morning afternoon isOff isHoliday'.split(' '), monthly: true },
  { path: 'leave/types', title: 'Leave types', permission: 'Leave.Read', resource: 'leave/types',
    write: 'Leave.Manage', action: 'Add type', hint: 'A type defines the name and paid status. Configure its rules separately.',
    fields: 'code name isPaid isActive'.split(' '), monthly: false },
  { path: 'leave/policies', title: 'Leave policies', permission: 'Leave.Manage', resource: 'leave/policies',
    write: 'Leave.Manage', action: 'New policy', hint: 'Create a dated policy for each location. Close the old policy before replacing it.',
    fields: 'locationName name effectiveFrom effectiveTo frequency annualDays yearStartMonth eligibilityDays prorate carryLimit minDays maxDays allowHalf sandwich negativeLimit'.split(' '), monthly: false },
];

export const caption: Record<string,string> = {
  name: 'Name', weeklyOffMask: 'Weekly offs', inUtc: 'In · IST', outUtc: 'Out · IST', atUtc: 'Punch · IST',
  employeeCode: 'Employee', workedMinutes: 'Worked', locationName: 'Location', isOff: 'Weekly off',
  morning: 'Morning', afternoon: 'Afternoon', isLocked: 'Locked', yearStartMonth: 'Year starts',
  isActive: 'Active', endsNextDay: 'Overnight', isPaid: 'Paid', isHoliday: 'Holiday', units: 'Days',
  minDays: 'Min days', maxDays: 'Max days', startTime: 'Start', endTime: 'End', allowHalf: 'Half days',
  negativeLimit: 'Negative limit', carryLimit: 'Carry limit', eligibilityDays: 'Wait (days)'
};

export const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

export function istDate(now = new Date()) {
  return new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Kolkata' }).format(now);
}

export function show(field: string, value: unknown): string {
  if (value === null || value === undefined) return '—';
  if (field === 'weeklyOffMask') return weekdays.filter((_, i) => Number(value) & (1 << i)).join(', ') || 'None';
  if (field === 'morning' || field === 'afternoon') return value ? 'Leave' : '—';
  if (field === 'workedMinutes') return Math.floor(Number(value) / 60) + 'h ' + Number(value) % 60 + 'm';
  if (field.endsWith('Utc')) {
    return new Intl.DateTimeFormat('en-IN', { timeZone: 'Asia/Kolkata', day: 'numeric', month: 'short',
      hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(new Date(String(value).replace(/Z$/, '') + 'Z'));
  }
  if (typeof value === 'boolean') return value ? 'Yes' : 'No';
  if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}T/.test(value)) {
    return new Intl.DateTimeFormat('en-IN', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric',
      timeZone: 'UTC' }).format(new Date(value.slice(0,10)));
  }
  return String(value);
}
