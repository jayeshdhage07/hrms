import { ChangeDetectionStrategy, Component, input } from '@angular/core';
import { FormControl } from '@angular/forms';
import { Listing, Operation } from './listing';

@Component({
  selector: 'hr-status', standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    @if (operation().busy()) { <p role="status">Working…</p> }
    @if (operation().error()) { <p role="alert">{{ operation().error() }}</p> }
    @if (operation().notice()) { <p role="status">{{ operation().notice() }}</p> }`,
})
export class StatusComponent {
  readonly operation = input.required<Operation>();
}

@Component({
  selector: 'hr-list', standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    @let model = list();
    <form class="tools" (submit)="$event.preventDefault(); model.search = search.value; model.load()">
      <input type="search" [formControl]="search" aria-label="Search records" maxlength="100" placeholder="Search">
      <button matButton="outlined" type="submit">Search</button>
      <select aria-label="Order by" #order [value]="model.sort" (change)="model.sort=order.value; model.load()">
        @for (key of keys(model.orders); track key) {
          <option [value]="key">{{model.orders[key]}}</option>
        }
      </select>
      <button matButton type="button" (click)="model.descending=!model.descending; model.load()">
        {{ model.descending ? '↓ Descending' : '↑ Ascending' }}
      </button>
    </form>
    <hr-status [operation]="model.op" />
    @if (!model.op.busy() && !model.op.error()) {
      @if (!model.rows().length) { <p role="status">No records found.</p> }
      <div class="scroll"><ng-content /></div>
      <div class="actions">
        <span role="status">{{ model.total() }} records · Page {{ model.page() }}</span>
        <button matButton [disabled]="model.page() <= 1" (click)="model.load(model.page()-1)">Previous</button>
        <button matButton [disabled]="model.page()*model.size >= model.total()" (click)="model.load(model.page()+1)">Next</button>
      </div>
    }`,
})
export class ListToolsComponent<T> {
  readonly list = input.required<Listing<T>>();
  readonly search = new FormControl('', { nonNullable: true });
  readonly keys = Object.keys;
}
