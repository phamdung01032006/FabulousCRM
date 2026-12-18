#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Điền phiếu cọc gốc khi tạo hủy cọc trên cơ sở VehicleDeposit (DC01).
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	If TypeOf(FillingData) = Type("DocumentRef.VehicleDeposit") And Not ValueIsFilled(BaseDeposit) Then
		BaseDeposit = FillingData;
	EndIf;

EndProcedure

// Kiểm tra quyền quản lý trước khi ghi/xác nhận hủy cọc.
//
Procedure BeforeWrite(Cancel, WriteMode, PostingMode)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not AccessControlService.CheckManagerAction() Then
		Cancel = True;
		Return;
	EndIf;

	If SettlementConfirmed Then
		If Not ValueIsFilled(ConfirmedBy) Then
			ConfirmedBy = AccessControlService.CurrentEmployee();
		EndIf;
		If Not ValueIsFilled(ConfirmedAt) Then
			ConfirmedAt = CurrentSessionDate();
		EndIf;
	EndIf;  
	
	If WriteMode = DocumentWriteMode.UndoPosting And Not AccessControlService.IsManagerRole() Then
		    ShowUserMessage("Chỉ Quản lý kinh doanh mới có quyền hủy ghi sổ chứng từ Hủy đặt cọc.");
		    Cancel = True;
	    Return;
	EndIf;

EndProcedure

// Ghi sổ hủy cọc: giải phóng cam kết, cập nhật trạng thái xe, khôi phục/đóng nhu cầu và đối sánh lại nếu mở bán lại (DC03).
//
Procedure Posting(Cancel, PostingMode)

	RegisterRecords.ActiveReservations.Write = True;
	RegisterRecords.VehicleAvailability.Write = True;

	DepositHeader = ReadBaseDepositHeader(BaseDeposit);
	If DepositHeader = Undefined Then
		ShowUserMessage("Không tìm thấy phiếu đặt cọc gốc hợp lệ.");
		Cancel = True;
		Return;
	EndIf;

	SalesValidationService.AcquireVehicleAndDemandLock(DepositHeader.Vehicle, DepositHeader.Demand);

	CancelData = New Structure;
	CancelData.Insert("BaseDeposit", BaseDeposit);
	CancelData.Insert("Reason", Reason);
	CancelData.Insert("SettlementReference", SettlementReference);
	CancelData.Insert("SettlementConfirmed", SettlementConfirmed);
	CancelData.Insert("DemandContinues", DemandContinues);
	CancelData.Insert("LossReason", LossReason);
	CancelData.Insert("ReleaseAgain", ReleaseAgain);

	Validation = SalesValidationService.ValidateCancellation(CancelData, PointInTime());
	If Not Validation.IsValid Then
		ShowUserMessage(Validation.ErrorMessage);
		Cancel = True;
		Return;
	EndIf;

	DepositInfo = Validation.DepositInfo;
	CurrentState = SalesValidationService.GetVehicleState(DepositInfo.Vehicle, PointInTime());

	// 1. Ghi giảm cam kết ActiveReservations về 0
	ResRecord = RegisterRecords.ActiveReservations.Add();
	ResRecord.RecordType = AccumulationRecordType.Expense;
	ResRecord.Period = Date;
	ResRecord.Vehicle = DepositInfo.Vehicle;
	ResRecord.Demand = DepositInfo.Demand;
	ResRecord.BaseDeposit = BaseDeposit;
	ResRecord.ReservedQuantity = 1;

	// 2. Cập nhật trạng thái xe (Available nếu mở bán lại, ngược lại Suspended)
	NewStatus = ?(ReleaseAgain, Enums.VehicleStatus.Available, Enums.VehicleStatus.Suspended);
	NewReleaseDate = ?(ReleaseAgain, Date, CurrentState.ReleaseDate);

	AvailRecord = RegisterRecords.VehicleAvailability.Add();
	AvailRecord.Period = Date;
	AvailRecord.Vehicle = DepositInfo.Vehicle;
	AvailRecord.Status = NewStatus;
	AvailRecord.ListPrice = CurrentState.ListPrice;
	AvailRecord.ReleaseDate = NewReleaseDate;
	AvailRecord.ChangedBy = ?(ValueIsFilled(ConfirmedBy), ConfirmedBy, AccessControlService.CurrentEmployee());

	RegisterRecords.ActiveReservations.Write();
	RegisterRecords.VehicleAvailability.Write();

	// 3. Khôi phục hoặc đóng nhu cầu
	OpportunityService.ProcessCancellation(
		DepositInfo.Demand,
		DepositInfo.Vehicle,
		DemandContinues,
		LossReason,
		Reason,
		Ref);

	// 4. Nếu xe mở bán lại -> chạy đối sánh ngược (MI01)
	If ReleaseAgain Then
		NewState = New Structure("Status, ListPrice", Enums.VehicleStatus.Available, CurrentState.ListPrice);
		MatchingInternalService.ProcessVehicleAvailabilityChange(DepositInfo.Vehicle, NewState, Ref);
	EndIf;

	AccessControlService.WriteBusinessAudit(
		"DepositCancellation",
		Ref,
		StrTemplate("Hủy cọc %1; Xe: %2; Bán lại: %3",
			String(BaseDeposit), String(DepositInfo.Vehicle), ?(ReleaseAgain, "Có", "Không")));

EndProcedure

Procedure UndoPosting(Cancel)
    If Not AccessControlService.IsManagerRole() Then
        ShowUserMessage("Không được phép hủy ghi sổ chứng từ Hủy đặt cọc (DepositCancellation).");
        Cancel = True;
    EndIf;
EndProcedure

#EndRegion

#Region Private

Function ReadBaseDepositHeader(BaseDepositRef)

	If Not ValueIsFilled(BaseDepositRef) Then
		Return Undefined;
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT
	|	Doc.Vehicle AS Vehicle,
	|	Doc.Demand AS Demand
	|FROM
	|	Document.VehicleDeposit AS Doc
	|WHERE
	|	Doc.Ref = &BaseDepositRef";
	Query.SetParameter("BaseDepositRef", BaseDepositRef);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Info = New Structure;
		Info.Insert("Vehicle", Selection.Vehicle);
		Info.Insert("Demand", Selection.Demand);
		Return Info;
	EndIf;

	Return Undefined;

EndFunction

Procedure ShowUserMessage(Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Message();

EndProcedure

#EndRegion

#EndIf
