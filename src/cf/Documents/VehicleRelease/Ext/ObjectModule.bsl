#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Tự động điền người thực hiện khi tạo chứng từ mở bán / cập nhật nguồn xe.
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	If Not ValueIsFilled(PerformedBy) Then
		PerformedBy = AccessControlService.CurrentEmployee();
	EndIf;

	If Not ValueIsFilled(Action) Then
		Action = Enums.ReleaseAction.OpenForSale;
	EndIf;

EndProcedure

// Kiểm tra quyền và dữ liệu cơ bản trước khi ghi (VR02).
//
Procedure BeforeWrite(Cancel, WriteMode, PostingMode)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not AccessControlService.CheckVehicleEditor() Then
		Cancel = True;
		Return;
	EndIf;

	If Not ValueIsFilled(PerformedBy) Then
		PerformedBy = AccessControlService.CurrentEmployee();
	EndIf;

	If WriteMode = DocumentWriteMode.UndoPosting And Not AccessControlService.IsManagerRole() Then
		ShowUserMessage("Chỉ Quản lý kinh doanh mới có quyền hủy ghi sổ chứng từ nguồn xe.");
		Cancel = True;
		Return;
	EndIf;

EndProcedure

// Ghi sổ trạng thái xe và kích hoạt đối sánh ngược tự động (VR03 -> MI01 / MI02).
//
Procedure Posting(Cancel, PostingMode)

	RegisterRecords.VehicleAvailability.Write = True;

	SalesValidationService.AcquireVehicleAndDemandLock(Vehicle);

	Validation = SalesValidationService.ValidateRelease(
		Vehicle,
		Action,
		ListPrice,
		PapersConfirmed,
		Reason,
		Undefined,
		PointInTime());

	If Not Validation.IsValid Then
		ShowUserMessage(Validation.ErrorMessage);
		Cancel = True;
		Return;
	EndIf;

	NewStatus = Enums.VehicleStatus.Available;
	NewPrice = ListPrice;
	NewReleaseDate = Date;

	If Action = Enums.ReleaseAction.UpdatePrice Then
		NewStatus = Enums.VehicleStatus.Available;
		NewPrice = ListPrice;
		If ValueIsFilled(Validation.CurrentState.ReleaseDate) Then
			NewReleaseDate = Validation.CurrentState.ReleaseDate;
		EndIf;
	ElsIf Action = Enums.ReleaseAction.SuspendSale Then
		NewStatus = Enums.VehicleStatus.Suspended;
		NewPrice = Validation.CurrentState.ListPrice;
		NewReleaseDate = Validation.CurrentState.ReleaseDate;
	EndIf;

	Record = RegisterRecords.VehicleAvailability.Add();
	Record.Period = Date;
	Record.Vehicle = Vehicle;
	Record.Status = NewStatus;
	Record.ListPrice = NewPrice;
	Record.ReleaseDate = NewReleaseDate;
	Record.ChangedBy = PerformedBy;

	// Ghi movement trước khi chạy đối sánh ngược trong cùng giao dịch
	RegisterRecords.VehicleAvailability.Write();

	NewState = New Structure("Status, ListPrice", NewStatus, NewPrice);
	MatchingInternalService.ProcessVehicleAvailabilityChange(Vehicle, NewState, Ref);

	If Action = Enums.ReleaseAction.SuspendSale Then
		MatchingInternalService.RecoverAffectedDemands(Vehicle, Undefined, Ref);
	EndIf;

	AccessControlService.WriteBusinessAudit(
		"VehicleRelease",
		Ref,
		StrTemplate("Xe: %1; Thao tác: %2; Giá: %3", String(Vehicle), String(Action), NewPrice));

EndProcedure

// Chặn nhân viên nghiệp vụ tự ý hủy ghi sổ chứng từ đã post (VR04).
//
Procedure UndoPosting(Cancel)

	If Not AccessControlService.IsManagerRole() Then
		ShowUserMessage("Không được phép hủy ghi sổ chứng từ VehicleRelease.");
		Cancel = True;
	EndIf;

EndProcedure

#EndRegion

#Region Private

Procedure ShowUserMessage(Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Message();

EndProcedure

#EndRegion

#EndIf
