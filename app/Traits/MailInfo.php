<?php

namespace App\Traits;

use App\Models\MailSetting;

trait MailInfo
{
    /**
     * Apply database mail settings to Laravel 10 mailer configuration and purge cached transport.
     */
    public function setMailInfo($mail_setting): void
    {
        if (!$mail_setting) {
            return;
        }

        $rawDriver = strtolower(trim((string) ($mail_setting->driver ?? 'smtp')));
        $driver = match ($rawDriver) {
            '', 'smtp' => 'smtp',
            'mail', 'sendmail' => 'sendmail',
            'log', 'array', 'failover', 'ses', 'mailgun', 'postmark' => $rawDriver,
            default => 'smtp',
        };

        $encryption = trim((string) ($mail_setting->encryption ?? 'tls'));
        $encryption = ($encryption === '' || strtolower($encryption) === 'null' || strtolower($encryption) === 'none')
            ? null
            : $encryption;

        config()->set('mail.default', $driver);
        config()->set('mail.mailers.smtp.host', $mail_setting->host);
        config()->set('mail.mailers.smtp.port', (int) ($mail_setting->port ?: 587));
        config()->set('mail.mailers.smtp.username', $mail_setting->username);
        config()->set('mail.mailers.smtp.password', $mail_setting->password);
        config()->set('mail.mailers.smtp.encryption', $encryption);

        if (!empty($mail_setting->from_address)) {
            config()->set('mail.from.address', $mail_setting->from_address);
        }
        if (!empty($mail_setting->from_name)) {
            config()->set('mail.from.name', $mail_setting->from_name);
        }

        // Keep legacy flat keys synchronized for any caller inspecting them directly.
        config()->set('mail.driver', $driver);
        config()->set('mail.host', $mail_setting->host);
        config()->set('mail.port', (int) ($mail_setting->port ?: 587));
        config()->set('mail.username', $mail_setting->username);
        config()->set('mail.password', $mail_setting->password);
        config()->set('mail.encryption', $encryption);

        if (app()->bound('mail.manager')) {
            app('mail.manager')->purge($driver);
        }
    }

    /**
     * Configure mail transport from DB mail_settings first, falling back to valid .env config.
     */
    public function configureActiveMailTransport(): bool
    {
        $mailSetting = MailSetting::latest()->first();
        if ($mailSetting && trim((string) $mailSetting->host) !== '') {
            $this->setMailInfo($mailSetting);
            return true;
        }

        $defaultMailer = strtolower(trim((string) config('mail.default', '')));
        if (in_array($defaultMailer, ['log', 'array', 'sendmail'], true)) {
            return true;
        }

        if ($defaultMailer === 'smtp') {
            $host = trim((string) config('mail.mailers.smtp.host', ''));
            $username = trim((string) config('mail.mailers.smtp.username', ''));
            $isPlaceholderMailgun = $host === 'smtp.mailgun.org' && $username === '';
            if ($host !== '' && !$isPlaceholderMailgun) {
                return true;
            }
        }

        return false;
    }
}
