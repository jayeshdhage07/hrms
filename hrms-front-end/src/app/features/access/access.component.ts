import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, DestroyRef, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormBuilder, FormControl, Validators } from '@angular/forms';
import { ActivatedRoute, Router } from '@angular/router';
import { finalize, map, Observable } from 'rxjs';
import { AuthService, Grant } from '../../core/auth/auth.service';
import { DATA_SCOPES, DataScope } from '../../shared/enums';
import { AccessService, Account, Page, Role } from './access.service';

interface Item { id: number; label: string; detail?: string }

@Component({
  standalone: false,
  changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './access.component.html',
  styleUrl: './access.component.scss',
})
export class AccessComponent {
  protected readonly auth = inject(AuthService);
  protected readonly api = inject(AccessService);
  private readonly route = inject(ActivatedRoute).snapshot;
  private readonly router = inject(Router);
  private readonly destroy = inject(DestroyRef);
  private readonly fb = inject(FormBuilder).nonNullable;
  protected readonly users = this.route.data['permission'] === 'User.Manage';
  protected readonly base = this.users ? '/access/users' : '/access/roles';
  protected readonly detail = this.route.paramMap.has('id');
  protected readonly id = Number(this.route.paramMap.get('id'));
  protected readonly user = signal<Account | null>(null);
  protected readonly role = signal<Role | null>(null);
  protected readonly page = signal(1);
  protected readonly total = signal(0);
  protected readonly items = signal<Item[]>([]);
  protected readonly busy = signal(false);
  protected readonly error = signal('');
  protected readonly status = signal('');
  protected readonly assignments = signal<number[]>([]);
  protected readonly grants = signal<Grant[]>([]);
  protected readonly scopes: readonly DataScope[] = DATA_SCOPES;
  protected readonly account = this.fb.group({
    employeeId: new FormControl<number | null>(null, [Validators.min(1), Validators.max(2147483647), Validators.pattern(/^\d+$/)]),
    active: true,
    email: ['', this.detail ? [] : [Validators.required, Validators.email, Validators.maxLength(256)]],
    password: ['', this.detail ? [] : [Validators.required, Validators.minLength(15), Validators.maxLength(128), Validators.pattern(/.*\S.*/)]],
  });
  protected readonly name = this.fb.control('', [Validators.required, Validators.maxLength(50), Validators.pattern(/.*\S.*/)]);

  protected readonly roleForm = this.fb.group({ name: this.name });
  constructor() { this.reload(); }

  private run<T>(action: Observable<T>, done: (result: T) => void) {
    if (this.busy()) return;
    this.error.set('');
    this.status.set('');
    this.busy.set(true);
    action.pipe(takeUntilDestroyed(this.destroy), finalize(() => this.busy.set(false))).subscribe({
      next: done,
      error: (e: HttpErrorResponse) => this.error.set(e.status === 409 ?
        'A duplicate or a newer version exists. Reload and check your changes.' :
        e.status === 404 ? 'Record not found.' : e.status === 400 ? 'Check all fields and try again.' :
        'The request failed. Please try again.'),
    });
  }

  protected reload() {
    if (!this.detail) return this.list(1);
    if (!Number.isSafeInteger(this.id) || this.id < 1) return this.error.set('Invalid record.');
    if (this.users) {
      this.run(this.api.user(this.id), user => {
        this.user.set(user);
        this.account.patchValue({ employeeId: user.employeeId, active: user.isActive });
        this.assignments.set(user.memberships.map(m => m.roleId));
        if (this.auth.has('Role.Manage')) this.loadChoices();
      });
    } else {
      this.run(this.api.role(this.id), role => {
        this.role.set(role);
        this.grants.set(role.grants);
        this.loadChoices();
      });
    }
  }

  private loadChoices() {
    // Allow the detail request to complete before starting pagination.
    queueMicrotask(() => { if (!this.destroy.destroyed) this.list(1); });
  }

  protected list(page: number) {
    let query: Observable<Page<Item>>;
    if (!this.detail && this.users) {
      query = this.api.users(page).pipe(map(p => ({ total: p.total, items: p.items.map(u => ({
        id: u.userId, label: u.email, detail: u.isActive ? 'Active' : 'Inactive',
      })) })));
    } else if (this.detail && !this.users) {
      query = this.api.permissions(page).pipe(map(p => ({ total: p.total, items: p.items.map(p => ({
        id: p.permissionId, label: p.code,
      })) })));
    } else {
      query = this.api.roles(page).pipe(map(p => ({ total: p.total, items: p.items.map(r => ({
        id: r.roleId, label: r.name, detail: r.grants.length + ' grants',
      })) })));
    }
    this.run(query, result => {
      this.items.set(result.items);
      this.total.set(result.total);
      this.page.set(page);
    });
  }

  protected create() {
    const { email, employeeId, password } = this.account.getRawValue();
    if (this.users ? this.account.invalid : this.name.invalid) return;
    this.run(this.users ? this.api.createUser(email, employeeId, password) : this.api.createRole(this.name.value),
      result => { void this.router.navigate([this.base, result.id]); });
  }

  protected update(user: Account) {
    const { active, employeeId } = this.account.getRawValue();
    if (this.account.valid) this.save(this.api.update(user, active, employeeId));
  }

  protected save(action: Observable<void>) {
    this.run(action, () => { void this.router.navigateByUrl(this.base); });
  }

  protected revoke(user: Account) {
    this.run(this.api.revoke(user.userId), () => this.status.set('All sessions revoked.'));
  }

  protected toggleRole(id: number) {
    this.assignments.update(ids => ids.includes(id) ? ids.filter(v => v !== id) : [...ids, id]);
  }

  protected allowed(code: string, scope: Grant['dataScope']) {
    if (code.startsWith('Employee.Read.')) return code === 'Employee.Read.' + scope;
    return !['User.Manage', 'Role.Manage', 'Privacy.Manage', 'Org.Read', 'Org.Manage'].includes(code) || scope === 'All';
  }

  protected selected(code: string, scope: Grant['dataScope']) {
    return this.grants().some(g => g.code === code && g.dataScope === scope);
  }

  protected toggleGrant(code: string, dataScope: Grant['dataScope']) {
    const exists = this.selected(code, dataScope);
    this.grants.update(grants => exists ? grants.filter(g => g.code !== code || g.dataScope !== dataScope) :
      [...grants, { code, dataScope }]);
  }
}
