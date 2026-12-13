<?php

namespace App\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Support\Facades\Log;

class StoreExpenseRequest extends FormRequest
{
    /**
     * Determine if the user is authorized to make this request.
     */
    public function authorize(): bool
    {
        return true;
    }

    /**
     * Get the validation rules that apply to the request.
     *
     * @return array<string, \Illuminate\Contracts\Validation\ValidationRule|array<mixed>|string>
     */
    public function rules(): array
    {
        Log::info('Raw request data:', $this->all());

        return [
            'expense_category_id' => ['required', 'exists:expense_categories,id'],
            'warehouse_id' => ['required', 'exists:warehouses,id'],
            'amount' => ['nullable', 'numeric', 'min:0.01'],
            'qty' => ['nullable', 'numeric', 'min:0.001'],
            'unit' => ['nullable', 'string', 'max:50'],
            'unit_id' => ['nullable', 'integer'],
            'unit_price' => ['nullable', 'numeric', 'min:0'],
            'account_id' => ['required', 'exists:accounts,id'],
            'note' => ['nullable', 'string', 'max:500'],
        ];
    }
}
