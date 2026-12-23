import { ChangeDetectionStrategy, Component, inject, input, OnInit, signal } from '@angular/core';
import { FormControl } from '@angular/forms';
import { map } from 'rxjs';
import { Operation } from '../../shared/listing';
import { OrganisationService, MasterKind } from '../organisation/organisation.service';
import { EmployeeService } from './employee.service';

interface Option { id: number; name: string }

@Component({
  selector: 'hr-picker', standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <label>{{ label() }}
      <select [formControl]="control()">
        <option [ngValue]="null">{{ empty() }}</option>
        @if (control().value && !listed()) {
          <option [ngValue]="control().value">{{ selectedName() || 'Selected record #' + control().value }}</option>
        }
        @for (option of options(); track option.id) {
          <option [ngValue]="option.id">{{ option.name }}</option>
        }
      </select>
    </label>
    <details>
      <summary>Find {{ label() | lowercase }}</summary>
      <input type="search" placeholder="Type a name or code" [attr.aria-label]="'Search ' + label()"
        maxlength="100" #text (keydown.enter)="$event.preventDefault(); load(text.value, 1)">
      <button type="button" matButton (click)="load(text.value, 1)">Find</button>
      @if (page() > 1) { <button type="button" matButton (click)="load(lastSearch, page()-1)">Previous</button> }
      @if (page()*20 < total()) { <button type="button" matButton (click)="load(lastSearch, page()+1)">More</button> }
    </details>
    <hr-status [operation]="op" />
    @if (!op.busy() && !op.error() && !options().length) { <small>No matches</small> }`,
  styles: ['summary { cursor:pointer; margin:.5rem 0; color:#5046c6; font-size:.85rem } select { width:100% }'],
})
export class PickerComponent implements OnInit {
  private readonly org = inject(OrganisationService);
  private readonly employees = inject(EmployeeService);
  readonly kind = input.required<MasterKind | 'manager'>();
  readonly label = input.required<string>();
  readonly control = input.required<FormControl<number | null>>();
  readonly empty = input('Select');
  readonly selectedName = input<string | null>('');
  readonly exclude = input<number>();
  readonly op = new Operation();
  readonly options = signal<Option[]>([]);
  readonly page = signal(1);
  readonly total = signal(0);
  lastSearch = '';
  listed() { return this.options().some(x => x.id === this.control().value); }
  ngOnInit() { this.load('', 1); }
  load(search: string, pageNumber: number) {
    const kind = this.kind();
    const query = { search, pageNumber, pageSize: 20, sort: 'Name' };
    const request = kind === 'manager'
      ? this.employees.list({ ...query, managersOnly: true }).pipe(map(p => ({ total: p.total,
          items: p.items.filter(e => e.employeeId !== this.exclude()).map(e => ({
            id: e.employeeId, name: e.firstName + ' ' + e.lastName + ' · ' + e.employeeCode,
          })) })))
      : this.org.list(kind, { ...query, isActive: true }).pipe(map(p => ({ total: p.total,
          items: p.items.map(m => ({ id: m.id, name: m.name + ' · ' + m.code })) })));
    this.op.run(request, p => {
      this.options.set(p.items);
      this.page.set(pageNumber);
      this.total.set(p.total);
      this.lastSearch = search;
    }, true);
  }
}
