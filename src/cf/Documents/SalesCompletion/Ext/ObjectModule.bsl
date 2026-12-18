#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Điền phiếu cọc gốc khi tạo hoàn tất bán trên cơ sở VehicleDeposit (SC01).
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	If TypeOf(FillingData) = Type("DocumentRef.VehicleDeposit") And Not ValueIsFilled(BaseDeposit) Then
		BaseDeposit = FillingData;
	EndIf;

EndProcedure

// Kiểm tra quyền quản lý trước khi ghi hoàn tất bán.
//
Procedure BeforeWrite(Cancel, WriteMode, PostingMode)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not AccessControlService.CheckManagerAction() Then
		Cancel = True;
		Return;
	EndIf;

	If PaymentCompleted And HandoverConfirmed Then
		If Not ValueIsFilled(ConfirmedBy) Then
			ConfirmedBy = AccessControlService.CurrentEmployee();
		EndIf;
	EndIf; 
	
	If WriteMode = DocumentWriteMode.UndoPosting And Not AccessControlService.IsManagerRole() Then
	    ShowUserMessage("Chỉ Quản lý kinh doanh mới có quyền hủy ghi sổ chứng từ Hoàn tất bán xe.");
	    Cancel = True;
	    Return;
	EndIf;
EndProcedure

// Ghi sổ hoàn tất bán: giải phóng cam kết, chuyển xe Sold, ghi doanh số SalesResults và chốt Won (SC03, SR01).
//
Procedure Posting(Cancel, PostingMode)

	RegisterRecords.ActiveReservations.Write = True;
	RegisterRecords.VehicleAvailability.Write = True;
	RegisterRecords.SalesResults.Write = True;

	DepositHeader = ReadBaseDepositHeader(BaseDeposit);
	If DepositHeader = Undefined Then
		ShowUserMessage("Không tìm thấy phiếu đặt cọc gốc hợp lệ.");
		Cancel = True;
		Return;
	EndIf;

	SalesValidationService.AcquireVehicleAndDemandLock(DepositHeader.Vehicle, DepositHeader.Demand);

	CompletionData = New Structure;
	CompletionData.Insert("BaseDeposit", BaseDeposit);
	CompletionData.Insert("ActualSalePrice", ActualSalePrice);
	CompletionData.Insert("PaymentReference", PaymentReference);
	CompletionData.Insert("PaymentCompleted", PaymentCompleted);
	CompletionData.Insert("HandoverReference", HandoverReference);
	CompletionData.Insert("HandoverConfirmed", HandoverConfirmed);
	CompletionData.Insert("HandoverAt", HandoverAt);
	CompletionData.Insert("Note", Note);

	Validation = SalesValidationService.ValidateCompletion(CompletionData, PointInTime());
	If Not Validation.IsValid Then
		ShowUserMessage(Validation.ErrorMessage);
		Cancel = True;
		Return;
	EndIf;

	DepositInfo = Validation.DepositInfo;
	CurrentState = SalesValidationService.GetVehicleState(DepositInfo.Vehicle, PointInTime());

	// 1. Giảm cam kết ActiveReservations về 0
	ResRecord = RegisterRecords.ActiveReservations.Add();
	ResRecord.RecordType = AccumulationRecordType.Expense;
	ResRecord.Period = Date;
	ResRecord.Vehicle = DepositInfo.Vehicle;
	ResRecord.Demand = DepositInfo.Demand;
	ResRecord.BaseDeposit = BaseDeposit;
	ResRecord.ReservedQuantity = 1;

	// 2. Chuyển trạng thái xe thành Sold
	AvailRecord = RegisterRecords.VehicleAvailability.Add();
	AvailRecord.Period = Date;
	AvailRecord.Vehicle = DepositInfo.Vehicle;
	AvailRecord.Status = Enums.VehicleStatus.Sold;
	AvailRecord.ListPrice = ActualSalePrice;
	AvailRecord.ReleaseDate = CurrentState.ReleaseDate;
	AvailRecord.ChangedBy = ?(ValueIsFilled(ConfirmedBy), ConfirmedBy, AccessControlService.CurrentEmployee());

	// 3. Ghi doanh số vào SalesResults (SR01)
	SalesRecord = RegisterRecords.SalesResults.Add();
	SalesRecord.Period = Date;
	SalesRecord.Vehicle = DepositInfo.Vehicle;
	SalesRecord.Demand = DepositInfo.Demand;
	SalesRecord.Consultant = DepositInfo.Consultant;
	SalesRecord.Model = DepositInfo.Model;
	SalesRecord.Source = DepositInfo.Source;
	SalesRecord.VehiclesSold = 1;
	SalesRecord.SalesAmount = ActualSalePrice;

	RegisterRecords.ActiveReservations.Write();
	RegisterRecords.VehicleAvailability.Write();
	RegisterRecords.SalesResults.Write();

	// 4. Đóng nhu cầu thành Won, đóng task mở và kết thúc các quan hệ đối sánh
	OpportunityService.CompleteDemand(DepositInfo.Demand, DepositInfo.Vehicle, Ref);

	AccessControlService.WriteBusinessAudit(
		"SalesCompletion",
		Ref,
		StrTemplate("Hoàn tất bán xe %1; Doanh số: %2",
			String(DepositInfo.Vehicle), ActualSalePrice));

		EndProcedure
		
Procedure UndoPosting(Cancel)
    If Not AccessControlService.IsManagerRole() Then
        ShowUserMessage("Không được phép hủy ghi sổ chứng từ Hoàn tất bán xe (SalesCompletion).");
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
