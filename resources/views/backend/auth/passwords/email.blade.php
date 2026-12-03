<!DOCTYPE html>
<html lang="en">
  <head>
    <meta charset="utf-8">
    <meta http-equiv="X-UA-Compatible" content="IE=edge">
    <title>{{ (!empty($general_setting?->site_title) && !str_contains(strtolower($general_setting->site_title), 'zolo')) ? $general_setting->site_title : 'DK Enterprises' }} — Forgot Password</title>
    <meta name="description" content="Reset your DK Enterprises ERP password">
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
              <h4 class="font-weight-bold text-dark mt-2 mb-1">Forgot Password</h4>
              <p class="zolo-auth-tagline" style="color:#7AB443;">ACCOUNT RECOVERY</p>
            </div>

            @if (session('status'))
              <div class="auth-alert auth-alert-success alert-dismissible fade show" role="alert">
                <div class="auth-alert-icon"><i class="fa fa-check-circle"></i></div>
                <div class="auth-alert-content">
                  <div class="auth-alert-message">{{ session('status') }}</div>
                </div>
                <button type="button" class="close auth-alert-close" data-dismiss="alert" aria-label="Close">
                  <span aria-hidden="true">&times;</span>
                </button>
              </div>
            @endif

            @if(session()->has('message'))
              <div class="auth-alert auth-alert-success alert-dismissible fade show" role="alert">
                <div class="auth-alert-icon"><i class="fa fa-check-circle"></i></div>
                <div class="auth-alert-content">
                  <div class="auth-alert-message">{!! session()->get('message') !!}</div>
                </div>
                <button type="button" class="close auth-alert-close" data-dismiss="alert" aria-label="Close">
                  <span aria-hidden="true">&times;</span>
                </button>
              </div>
            @endif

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

            @if ($errors->has('email'))
              <div class="auth-alert auth-alert-danger alert-dismissible fade show" role="alert">
                <div class="auth-alert-icon"><i class="fa fa-exclamation-triangle"></i></div>
                <div class="auth-alert-content">
                  <div class="auth-alert-message">{{ $errors->first('email') }}</div>
                </div>
                <button type="button" class="close auth-alert-close" data-dismiss="alert" aria-label="Close">
                  <span aria-hidden="true">&times;</span>
                </button>
              </div>
            @endif

            <form method="POST" action="{{ route('password.email') }}" id="forgot-password-form">
              @csrf
              <div class="form-group-modern">
                <label for="email" class="modern-label">{{ __('db.Email') }}</label>
                <div class="input-icon-wrapper">
                  <i class="fa fa-envelope input-icon"></i>
                  <input id="email" type="email" name="email" required class="form-control modern-input{{ $errors->has('email') ? ' is-invalid' : '' }}" value="{{ old('email') }}" placeholder="Enter your registered email" autocomplete="email" autofocus>
                </div>
              </div>

              <button type="submit" class="btn btn-primary btn-block btn-modern-submit">
                <span>Send Password Reset Link</span>
                <i class="fa fa-paper-plane ml-2"></i>
              </button>
            </form>

            <p class="register-section">
              <a href="{{ route('login') }}" class="signup"><i class="fa fa-arrow-left mr-1"></i> Back to Sign In</a>
            </p>
            @if(($general_setting->disable_signup ?? 1) == 0)
            <p class="register-section mt-2">
              {{ __('db.Do not have an account?') }}
              <a href="{{ url('register') }}" class="signup">{{ __('db.Register') }}</a>
            </p>
            @endif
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
  </body>
</html>
