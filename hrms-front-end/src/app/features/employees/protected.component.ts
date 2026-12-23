import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { FormBuilder, Validators } from '@angular/forms';
import { ActivatedRoute } from '@angular/router';
import { catchError, Observable, of, throwError } from 'rxjs';
import { Operation } from '../../shared/listing';
import { Bank, EmployeeService, Identity, Statutory } from './employee.service';

@Component({
  standalone: false, changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './protected.component.html',
})
export class ProtectedComponent {
  private readonly route = inject(ActivatedRoute).snapshot;
  private readonly api = inject(EmployeeService);
  private readonly fb = inject(FormBuilder).nonNullable;
  readonly id = Number(this.route.paramMap.get('id'));
  readonly section: 'identity' | 'bank' | 'statutory' = this.route.data['section'];
  readonly asOf = this.fb.control(new Intl.DateTimeFormat('sv-SE', {timeZone: 'Asia/Kolkata'}).format(new Date()), Validators.required);
  readonly read = new Operation();
  readonly write = new Operation();
  readonly ready = signal(false);
  readonly person = signal<Identity | null>(null);
  readonly bank = signal<Bank | null>(null);
  readonly statutory = signal<Statutory | null>(null);
  private readonly alpha = [Validators.maxLength(128), Validators.pattern(/^[a-zA-Z0-9]+$/)];
  readonly form = this.fb.group({
    gender: ['', this.section === 'identity' ? Validators.required : []],
    dateOfBirth: ['', this.section === 'identity' ? Validators.required : []],
    bankName: ['', this.section === 'bank' ? [Validators.required, Validators.maxLength(150)] : []],
    ifsc: ['', this.section === 'bank' ? [Validators.required, Validators.maxLength(20)] : []],
    account: ['', this.alpha], pan: ['', this.alpha], uan: ['', this.alpha], esi: ['', this.alpha],
    aadhaarLast4: ['', Validators.pattern(/^[0-9]{4}$/)],
    effectiveFrom: ['', this.section === 'identity' ? [] : Validators.required],
    effectiveTo: '',
  });

  constructor() { this.load(); }

  load() {
    if (this.asOf.invalid) return;
    this.ready.set(false);
    this.form.reset();
    this.write.error.set('');
    this.bank.set(null);
    this.statutory.set(null);
    this.person.set(null);
    const date = this.asOf.value;
    if (this.section === 'identity') {
      this.read.run(this.api.identity(this.id), p => {
        this.person.set(p);
        this.form.patchValue({ gender: p.gender, dateOfBirth: p.dateOfBirth.slice(0,10) });
        this.ready.set(true);
      }, true);
      return;
    }
    const request: Observable<Bank | Statutory> = this.section === 'bank'
      ? this.api.bank(this.id, date) : this.api.statutory(this.id, date);
    this.read.run(request.pipe(catchError((e: HttpErrorResponse) =>
      e.status === 404 ? of(null) : throwError(() => e))), data => {
      if (data && 'bankName' in data) {
        this.bank.set(data);
        this.form.patchValue({ bankName: data.bankName, ifsc: data.ifsc });
      } else this.statutory.set(data);
      this.form.patchValue({ effectiveFrom: data?.effectiveFrom.slice(0,10) ?? date, effectiveTo: data?.effectiveTo?.slice(0,10) ?? '' });
      this.ready.set(true);
    }, true);
  }

  save() {
    this.form.markAllAsTouched();
    const v = this.form.getRawValue();
    if (this.form.invalid || (v.effectiveTo && v.effectiveTo < v.effectiveFrom)) {
      this.write.error.set('Check the dates and identifier formats.');
      return;
    }
    const old = this.bank() ?? this.statutory();
    const period = { id: old?.id, rowVer: old?.rowVer, effectiveFrom: v.effectiveFrom, effectiveTo: v.effectiveTo || null };
    if (!old && ((this.section === 'bank' && !v.account) ||
      (this.section === 'statutory' && !(v.pan || v.uan || v.esi || v.aadhaarLast4)))) {
      this.write.error.set('Enter the account number or at least one statutory identifier.');
      return;
    }
    const request = this.section === 'identity' ? this.api.saveIdentity(this.id, {
      gender: v.gender, dateOfBirth: v.dateOfBirth, rowVer: this.person()!.rowVer,
    }) : this.section === 'bank' ? this.api.saveBank(this.id, {
      ...period, bankName: v.bankName, ifsc: v.ifsc, account: v.account || null,
    }) : this.api.saveStatutory(this.id, {
      ...period, pan: v.pan || null, uan: v.uan || null, esi: v.esi || null, aadhaarLast4: v.aadhaarLast4 || null,
    });
    this.write.run(request, () => {
      this.write.notice.set('Changes saved.');
      if (v.effectiveFrom) this.asOf.setValue(v.effectiveFrom);
      this.load();
    });
  }
}
