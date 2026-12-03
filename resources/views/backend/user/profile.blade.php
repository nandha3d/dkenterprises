@extends('backend.layout.main')
@section('content')
<x-settings-command-bar />

<x-success-message key="message3" />
<x-error-message key="message2" />
<x-error-message key="message1" />
<x-error-message key="not_permitted" />

<section class="forms">
    <div class="container-fluid">
        <div class="row">
            <div class="col-md-6">
                <div class="card">
                    <div class="card-header d-flex align-items-center">
                        <h4>{{__('db.Update User Profile')}}</h4>
                    </div>
                    <div class="card-body">
                        <p class="italic"><small>{{__('db.The field labels marked with * are required input fields')}}.</small></p>
                        {!! Form::open(['route' => ['user.profileUpdate', Auth::id()], 'method' => 'put']) !!}
                        <div class="row">
                            <div class="col-md-12">
                                <div class="form-group">
                                    <label>{{__('db.UserName')}} *</strong> </label>
                                    <input type="text" name="name" value="{{$lims_user_data->name}}" required class="form-control" />
                                    @if($errors->has('name'))
                                    <span>
                                       <strong>{{ $errors->first('name') }}</strong>
                                    </span>
                                    @endif
                                </div>
                                <div class="form-group">
                                    <label>{{__('db.Email')}} *</strong> </label>
                                    <input type="email" name="email" value="{{$lims_user_data->email}}" required class="form-control">
                                    @if($errors->has('email'))
                                    <span>
                                       <strong>{{ $errors->first('email') }}</strong>
                                    </span>
                                    @endif
                                </div>
                                <div class="form-group">
                                    <label>{{__('db.Phone Number')}} *</strong> </label>
                                    <input type="text" name="phone" value="{{$lims_user_data->phone}}" required class="form-control" />
                                </div>
                                <div class="form-group">
                                    <label>{{__('db.Company Name')}}</strong> </label>
                                    <input type="text" name="company_name" value="{{$lims_user_data->company_name}}" class="form-control" />
                                </div>
                                <div class="form-group">
                                    <input type="submit" value="{{__('db.submit')}}" class="btn btn-primary">
                                </div>
                            </div>
                        </div>
                        {!! Form::close() !!}
                    </div>
                </div>
            </div>

            <div class="col-md-6">
                <div class="card">
                    <div class="card-header d-flex align-items-center">
                        <h4>{{__('db.Change Password')}}</h4>
                    </div>
                    <div class="card-body">
                        {!! Form::open(['route' => ['user.password', Auth::id()], 'method' => 'put']) !!}
                        <div class="row">
                            <div class="col-md-12">
                                <div class="form-group">
                                    <label>{{__('db.Current Password')}} *</strong> </label>
                                    <div class="input-group">
                                        <input type="password" name="current_pass" id="current_pass" required autocomplete="current-password" class="form-control" />
                                        <div class="input-group-append">
                                            <button type="button" class="btn btn-outline-secondary toggle-profile-pass" data-target="#current_pass" title="Show/hide password"><i class="fa fa-eye-slash"></i></button>
                                        </div>
                                    </div>
                                    @if($errors->has('current_pass'))
                                        <small class="text-danger">{{ $errors->first('current_pass') }}</small>
                                    @endif
                                </div>
                                <div class="form-group">
                                    <label>{{__('db.New Password')}} *</strong> </label>
                                    <div class="input-group">
                                        <input type="password" name="new_pass" id="new_pass" required minlength="6" autocomplete="new-password" class="form-control">
                                        <div class="input-group-append">
                                            <button type="button" class="btn btn-outline-secondary toggle-profile-pass" data-target="#new_pass" title="Show/hide password"><i class="fa fa-eye-slash"></i></button>
                                        </div>
                                    </div>
                                    @if($errors->has('new_pass'))
                                        <small class="text-danger">{{ $errors->first('new_pass') }}</small>
                                    @endif
                                </div>
                                <div class="form-group">
                                    <label>{{__('db.Confirm Password')}} *</strong> </label>
                                    <div class="input-group">
                                        <input type="password" name="confirm_pass" id="confirm_pass" required minlength="6" autocomplete="new-password" class="form-control">
                                        <div class="input-group-append">
                                            <button type="button" class="btn btn-outline-secondary toggle-profile-pass" data-target="#confirm_pass" title="Show/hide password"><i class="fa fa-eye-slash"></i></button>
                                        </div>
                                    </div>
                                    @if($errors->has('confirm_pass'))
                                        <small class="text-danger">{{ $errors->first('confirm_pass') }}</small>
                                    @endif
                                </div>
                                <div class="form-group">
                                    <div class="registrationFormAlert" id="divCheckPasswordMatch">
                                    </div>
                                </div>
                                <div class="form-group">
                                    <input type="submit" value="{{__('db.submit')}}" class="btn btn-primary">
                                </div>
                            </div>
                        </div>
                        {!! Form::close() !!}
                    </div>
                </div>
            </div>
        </div>
    </div>
</section>


@endsection

@push('scripts')
<script type="text/javascript">
    $("ul#setting").siblings('a').attr('aria-expanded','true');
    $("ul#setting").addClass("show");
    $("ul#setting #user-menu").addClass("active");

    $('.toggle-profile-pass').on('click', function(){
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

    $('#confirm_pass').on('input', function(){

        if($('input[name="new_pass"]').val() != $('input[name="confirm_pass"]').val())
            $("#divCheckPasswordMatch").html("Password doesn't match!");
        else
            $("#divCheckPasswordMatch").html("Password matches!");

    });
</script>
@endpush
