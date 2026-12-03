<!DOCTYPE html>
<html lang="en">
  <head>
    <meta charset="utf-8">
    <meta http-equiv="X-UA-Compatible" content="IE=edge">
    <title>{{ (!empty($general_setting?->site_title) && !str_contains(strtolower($general_setting->site_title), 'zolo')) ? $general_setting->site_title : 'DK Enterprises' }} — Reset Password</title>
    <meta name="description" content="Set a new password for your DK Enterprises ERP account">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="robots" content="all,follow">
    <link rel="manifest" href="{{url('manifest.json')}}">
    <?php
      $authCssPath = public_path('css/auth.css');
      $authCssVer = file_exists($authCssPath) ? filemtime($authCssPath) : time();
    ?>
    @if(!config('database.connections.zoloerp_landlord'))
    <link rel="icon" type="image/png" href="{{ !empty($general_setting?->site_logo) ? url('logo', $general_setting->site_logo) : asset('images/dk_logo.png') }}" />
    <link rel="stylesheet" href="<?php echo asset('vendor/bootstrap/css/bootstrap.min.css') ?>" type="text/css">
    <link rel="preload" href="<?php echo asset('vendor/font-awesome/css/font-awesome.min.css') ?>" as="style" onload="this.onload=null;this.rel='stylesheet'">
    <noscript><link href="<?php echo asset('vendor/font-awesome/css/font-awesome.min.css') ?>" rel="stylesheet"></noscript>
    <link rel="stylesheet" href="<?php echo asset('css/auth.css') . '?v=' . $authCssVer ?>" id="theme-stylesheet" type="text/css">
    @else
    <link rel="icon" type="image/png" href="{{ !empty($general_setting?->site_logo) ? url('../../logo', $general_setting->site_logo) : asset('../../images/dk_logo.png') }}" />
    <link rel="stylesheet" href="<?php echo asset('../../vendor/bootstrap/css/bootstrap.min.css') ?>" type="text/css">
    <link rel="preload" href="<?php echo asset('../../vendor/font-awesome/css/font-awesome.min.css') ?>" as="style" onload="this.onload=null;this.rel='stylesheet'">
    <noscript><link href="<?php echo asset('../../vendor/font-awesome/css/font-awesome.min.css') ?>" rel="stylesheet"></noscript>
    <link rel="stylesheet" href="<?php echo asset('../../css/auth.css') . '?v=' . $authCssVer ?>" id="theme-stylesheet" type="text/css">
    @endif

    @if(!empty($general_setting?->font_css))
      {!! $general_setting->font_css !!}
    @else
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&family=Inter:wght@400;500;600;700&display=swap" rel="stylesheet">
    @endif
    {!! $general_setting?->auth_css ?? '' !!}
  </head>
  <body>
    <div class="page login-page">
      <div class="container">
        <div class="form-outer">
          <div class="form-inner">
            <div class="zolo-auth-logo">
              <a href="{{ url('/') }}" class="zolo-brand-identity" title="DK Enterprises" style="display:inline-flex;align-items:center;gap:10px;text-decoration:none;">
                <img src="{{ asset('images/dk_logo.png') }}?v={{ $authCssVer }}"
                     alt="DK Enterprises"
                     class="zolo-auth-brand-image"
                     style="height:64px;width:auto;border-radius:12px;">
              </a>
              <h4 class="font-weight-bold text-dark mt-2 mb-1">Reset Password</h4>
              <p class="zolo-auth-tagline" style="color:#7AB443;">SET NEW CREDENTIALS</p>
            </div>

            @if(session()->has('not_permitted'))
              <div class="auth-alert auth-alert-danger alert-dismissible fade show" role="alert">
                <div class="auth-alert-icon"><i class="fa fa-ban"></i></div>
                <div class="auth-alert-content">
                  <div class="auth-alert-message">{{ session()->get('not_permitted') }}</div>
                </div>
                <button type="button" class="close auth-alert-close" data-dismiss="alert" aria-label="Close">
                  <span aria-hidden="true">&times;</span>
                </button>
              </div>
            @endif

            @if ($errors->any())
              <div class="auth-alert auth-alert-danger alert-dismissible fade show" role="alert">
                <div class="auth-alert-icon"><i class="fa fa-exclamation-triangle"></i></div>
                <div class="auth-alert-content">
                  <div class="auth-alert-message">{{ $errors->first() }}</div>
                </div>
                <button type="button" class="close auth-alert-close" data-dismiss="alert" aria-label="Close">
                  <span aria-hidden="true">&times;</span>
                </button>
              </div>
            @endif

            <form method="POST" action="{{ route('password.update') }}" id="reset-password-form">
              @csrf
              <input type="hidden" name="token" value="{{ $token }}">

              <div class="form-group-modern">
                <label for="email" class="modern-label">{{ __('E-Mail Address') }}</label>
                <div class="input-icon-wrapper">
                  <i class="fa fa-envelope input-icon"></i>
                  <input id="email" type="email" class="form-control modern-input{{ $errors->has('email') ? ' is-invalid' : '' }}" name="email" value="{{ $email ?? old('email') }}" required autocomplete="email" autofocus>
                </div>
              </div>

              <div class="form-group-modern">
                <label for="password" class="modern-label">{{ __('Password') }}</label>
                <div class="input-icon-wrapper">
                  <i class="fa fa-lock input-icon"></i>
                  <input id="password" type="password" class="form-control modern-input{{ $errors->has('password') ? ' is-invalid' : '' }}" name="password" required minlength="6" placeholder="Minimum 6 characters" autocomplete="new-password">
                  <span class="password-toggle-btn toggle-reset-password" data-target="#password" title="Toggle password visibility">
                    <i class="fa fa-eye-slash"></i>
                  </span>
                </div>
              </div>

              <div class="form-group-modern">
                <label for="password-confirm" class="modern-label">{{ __('Confirm Password') }}</label>
                <div class="input-icon-wrapper">
                  <i class="fa fa-lock input-icon"></i>
                  <input id="password-confirm" type="password" class="form-control modern-input" name="password_confirmation" required minlength="6" placeholder="Re-enter new password" autocomplete="new-password">
                  <span class="password-toggle-btn toggle-reset-password" data-target="#password-confirm" title="Toggle password visibility">
                    <i class="fa fa-eye-slash"></i>
                  </span>
                </div>
              </div>

              <button type="submit" class="btn btn-primary btn-block btn-modern-submit">
                <span>{{ __('Reset Password') }}</span>
                <i class="fa fa-check ml-2"></i>
              </button>
            </form>

            <p class="register-section">
              <a href="{{ route('login') }}" class="signup"><i class="fa fa-arrow-left mr-1"></i> Back to Sign In</a>
            </p>
          </div>

          <div class="copyrights text-center">
            <p>&copy; {{ date('Y') }} <span class="external" style="color:#7AB443;font-weight:700;">{{ (!empty($general_setting?->site_title) && !str_contains(strtolower($general_setting->site_title), 'zolo')) ? $general_setting->site_title : config('app.name', 'DK Enterprises') }}</span>. All Rights Reserved.</p>
          </div>
        </div>
      </div>
    </div>

    @if(!config('database.connections.zoloerp_landlord'))
    <script type="text/javascript" src="<?php echo asset('vendor/jquery/jquery.min.js') ?>"></script>
    <script type="text/javascript" src="<?php echo asset('vendor/bootstrap/js/bootstrap.bundle.min.js') ?>"></script>
    @else
    <script type="text/javascript" src="<?php echo asset('../../vendor/jquery/jquery.min.js') ?>"></script>
    <script type="text/javascript" src="<?php echo asset('../../vendor/bootstrap/js/bootstrap.bundle.min.js') ?>"></script>
    @endif
    <script>
      $('.toggle-reset-password').on('click', function() {
        var target = $($(this).data('target'));
        var icon = $(this).find('i');
        if (target.attr('type') === 'password') {
          target.attr('type', 'text');
          icon.removeClass('fa-eye-slash').addClass('fa-eye');
        } else {
          target.attr('type', 'password');
          icon.removeClass('fa-eye').addClass('fa-eye-slash');
        }
      });
    </script>
  </body>
</html>
