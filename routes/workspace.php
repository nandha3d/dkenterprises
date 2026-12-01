<?php

use App\Http\Controllers\WorkspaceController;
use Illuminate\Support\Facades\Route;

Route::prefix('workspace')->middleware(['web', 'auth'])->group(function () {
    // Pages render inside the main application shell (sidebar, company switcher), which needs the shared settings.
    Route::get('/', [WorkspaceController::class, 'index'])->middleware(['company.context', 'common']);
    Route::post('context', [WorkspaceController::class, 'select']);
    Route::get('setup', [WorkspaceController::class, 'setup'])->middleware('common');
    Route::post('setup/branch/{branch}', [WorkspaceController::class, 'updateBranch'])->whereNumber('branch')->name('workspace.setup.branch.update');
    Route::match(['put', 'patch'], 'setup/branch/{branch}', [WorkspaceController::class, 'updateBranch'])->whereNumber('branch');
    Route::post('setup/warehouse/{warehouse}', [WorkspaceController::class, 'updateWarehouse'])->whereNumber('warehouse')->name('workspace.setup.warehouse.update');
    Route::match(['put', 'patch'], 'setup/warehouse/{warehouse}', [WorkspaceController::class, 'updateWarehouse'])->whereNumber('warehouse');
    Route::post('setup/{section}', [WorkspaceController::class, 'save'])->where('section', 'company|branch|warehouse');
});
Route::prefix('api/v1')->middleware(['api', 'auth:sanctum'])->group(function () {
    Route::get('companies', [WorkspaceController::class, 'companies']);
    Route::get('workspace', [WorkspaceController::class, 'index'])->middleware('company.context');
    Route::get('company-context/setup', [WorkspaceController::class, 'setup']);
    Route::match(['put', 'patch'], 'company-context/setup/branch/{branch}', [WorkspaceController::class, 'updateBranch'])->whereNumber('branch');
    Route::put('company-context/setup/{section}', [WorkspaceController::class, 'save'])->where('section', 'company|branch|warehouse');
});
