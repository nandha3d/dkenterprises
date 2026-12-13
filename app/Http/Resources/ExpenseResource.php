<?php

namespace App\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

class ExpenseResource extends JsonResource
{
    /**
     * Transform the resource into an array.
     *
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'date' => date("d-m-Y", strtotime($this->created_at)),
            'reference_no' => $this->reference_no,
            'warehouse' => $this->warehouse->name ?? 'N/A',
            'expense_category' => $this->expenseCategory->name ?? 'N/A',
            'qty' => (float) ($this->qty ?? 1),
            'unit' => $this->unit ?? $this->unitRef?->unit_name,
            'unit_id' => $this->unit_id,
            'unit_price' => $this->unit_price !== null ? (float) $this->unit_price : null,
            'amount' => number_format($this->amount, 2),
            'amount_value' => round((float) $this->amount, 2),
            'note' => substr($this->note ?? '', 0, 50) . (strlen($this->note ?? '') > 50 ? '...' : ''),
        ];
    }
}
