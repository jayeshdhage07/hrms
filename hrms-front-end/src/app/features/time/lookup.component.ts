import { ChangeDetectionStrategy, Component, inject, input, OnInit, signal } from '@angular/core';
import { FormControl } from '@angular/forms';
import { map } from 'rxjs';
import { Operation } from '../../shared/listing';
import { EmployeeService } from '../employees/employee.service';
import { OrganisationService } from '../organisation/organisation.service';
import { TimeService } from './time.service';

@Component({
  standalone: false, selector: 'hr-time-lookup', changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <label>{{label()}}
      <select [formControl]="control()" required>
        <option [ngValue]="0">Select</option>
        @if (control().value && !listed()) { <option [ngValue]="control().value">{{selected() || 'Selected #' + control().value}}</option> }
        @for (choice of choices(); track choice.id) { <option [ngValue]="choice.id">{{ choice.name }}</option> }
      </select>
    </label>
    <details>
      <summary>Find {{label() | lowercase}}</summary>
      <input #q type="search" maxlength="100" [attr.aria-label]="'Find ' + label()" (keydown.enter)="$event.preventDefault(); load(q.value,1)">
      <button type="button" matButton (click)="load(q.value,1)">Search</button>
      @if(page()>1){ <button type="button" matButton (click)="load(q.value,page()-1)">Previous</button> }
      @if(page()*20<total()){ <button type="button" matButton (click)="load(q.value,page()+1)">More</button> }
    </details>
    <hr-status [operation]="op"/>`,
  styles: ['select{width:100%} summary{cursor:pointer;font-size:.84rem;color:#5046c6;margin-top:.4rem}'],
})
export class TimeLookupComponent implements OnInit {
  private readonly people = inject(EmployeeService);
  private readonly org = inject(OrganisationService);
  private readonly api = inject(TimeService);
  readonly label = input.required<string>();
  readonly selected = input('');
  readonly source = input.required<'employees'|'locations'|'shifts'|'holiday-calendars'|'leave/types'>();
  readonly control = input.required<FormControl<number>>();
  readonly choices = signal<{id:number;name:string}[]>([]);
  readonly page = signal(1);
  readonly total = signal(0);
  readonly op = new Operation();
  listed() { return this.choices().some(x=>x.id===this.control().value); }
  ngOnInit() { this.load('',1); }

  load(search: string, pageNumber: number) {
    const params = { search, pageNumber, pageSize:20 };
    const source = this.source();
    const query = source === 'employees' ? this.people.list(params).pipe(map(p => ({ total:p.total,
      items: p.items.map(e=>({id:e.employeeId,name:e.employeeCode+' · '+e.firstName+' '+e.lastName})) }))) :
      source === 'locations' ? this.org.list('locations',{...params,isActive:true}) :
      this.api.list(source,params).pipe(map(p=>({ total:p.total,items:p.items.filter(x=>x.isActive).map(x=>({
        id:x.id, name:'locationName' in x ? x.locationName+' · '+x.name+' · '+x.effectiveFrom.slice(0,10) : x.name
      })) })));
    this.op.run(query, result=>{ this.choices.set(result.items); this.page.set(pageNumber); this.total.set(result.total); },true);
  }
}
