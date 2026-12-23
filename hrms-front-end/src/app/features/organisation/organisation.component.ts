import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { FormBuilder, Validators } from '@angular/forms';
import { ActivatedRoute } from '@angular/router';
import { Listing, Operation, Order } from '../../shared/listing';
import { OrganisationService, MasterKind, MasterRow } from './organisation.service';

@Component({
  standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './organisation.component.html',
})
export class OrganisationComponent {
  private readonly api = inject(OrganisationService);
  readonly kind: MasterKind = inject(ActivatedRoute).snapshot.data['kind'];
  readonly label = { locations: 'location', departments: 'department', designations: 'designation' }[this.kind];
  readonly location = this.kind === 'locations';
  readonly selected = signal<MasterRow | null>(null);
  readonly editing = signal(false);
  readonly mutation = new Operation();
  readonly orders: Order = { Name: 'Name', Code: 'Code', IsActive: 'Status' };
  readonly list = new Listing<MasterRow>(this.orders, q => this.api.list(this.kind, q));
  readonly form = inject(FormBuilder).nonNullable.group({
    code: ['', [Validators.required, Validators.maxLength(20), Validators.pattern(/.*\S.*/)]],
    name: ['', [Validators.required, Validators.maxLength(100), Validators.pattern(/.*\S.*/)]],
    city: ['', this.location ? [Validators.required, Validators.maxLength(100), Validators.pattern(/.*\S.*/)] : []],
    stateCode: ['', this.location ? [Validators.required, Validators.pattern(/^[A-Z]{2}$/)] : []],
    isActive: true,
  });

  constructor() {
    if (this.location) this.orders['City'] = 'City';
    this.list.load();
  }

  edit(row?: MasterRow) {
    this.selected.set(row ?? null);
    this.form.reset(row ?? {});
    this.mutation.error.set('');
    this.mutation.notice.set('');
    this.editing.set(true);
  }

  save() {
    if (this.form.invalid) { this.form.markAllAsTouched(); return; }
    const row = this.selected();
    const { code, name, city, stateCode, isActive } = this.form.getRawValue();
    this.mutation.run(this.api.save(this.kind, {
      code: code.trim(), name: name.trim(), isActive, rowVer: row?.rowVer,
      ...(this.location ? { city: city.trim(), stateCode } : {}),
    }, row?.id), () => {
      this.editing.set(false);
      this.mutation.notice.set('Saved successfully.');
      this.list.load(row ? this.list.page() : 1);
    });
  }
}
