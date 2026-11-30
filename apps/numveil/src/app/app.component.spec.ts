import { ComponentFixture, TestBed } from '@angular/core/testing';
import { RouterModule } from '@angular/router';

import { AppComponent } from './app.component';
import { SessionService } from './services/session.service';

const mockSessionService = {
  initializeConnection: jest.fn(),
};

describe('AppComponent', () => {
  let component: AppComponent;
  let fixture: ComponentFixture<AppComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [AppComponent, RouterModule.forRoot([])],
      providers: [{ provide: SessionService, useValue: mockSessionService }],
    }).compileComponents();

    fixture = TestBed.createComponent(AppComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });

  it('should initialize a session', () => {
    expect(mockSessionService.initializeConnection).toHaveBeenCalled();
  });

  it('should link to the legal pages in a new tab', () => {
    const links = Array.from(
      (fixture.nativeElement as HTMLElement).querySelectorAll('footer a'),
    ).map((link) => ({
      label: link.textContent?.trim(),
      href: link.getAttribute('href'),
      target: link.getAttribute('target'),
      rel: link.getAttribute('rel'),
    }));

    expect(links).toEqual([
      {
        label: 'Impressum',
        href: 'https://legal.tehwolf.de/impressum',
        target: '_blank',
        rel: 'noopener noreferrer',
      },
      {
        label: 'Datenschutz',
        href: 'https://legal.tehwolf.de/datenschutz',
        target: '_blank',
        rel: 'noopener noreferrer',
      },
    ]);
  });
});
