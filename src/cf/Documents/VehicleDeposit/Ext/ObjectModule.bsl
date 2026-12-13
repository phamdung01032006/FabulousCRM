#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Điền thông tin mặc định khi tạo mới phiếu đặt cọc.
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	DefaultDays = Constants.DefaultDepositDays.Get();
	If DefaultDays <= 0 Then
		DefaultDays = 7;
	EndIf;

	MinDeposit = Constants.MinimumDepositAmount.Get();
	If MinDeposit <= 0 Then
		MinDeposit = 10000000;
	EndIf;

	If Not ValueIsFilled(CreatedBy) Then
		CreatedBy = AccessControlService.CurrentEmployee();
	EndIf;

	If Not ValueIsFilled(ExpiresOn) Then
		ExpiresOn = BegOfDay(CurrentSessionDate()) + DefaultDays * 86400;
	EndIf;

	If MinDepositApplied <= 0 Then
		MinDepositApplied = MinDeposit;
	EndIf;

EndProcedure

// Tư vấn chỉ được lưu nháp; chỉ SalesManager được xác nhận nhận tiền và ghi sổ (VD02).
//
Procedure BeforeWrite(Cancel, WriteMode, PostingMode)

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not ValueIsFilled(CreatedBy) Then
		CreatedBy = AccessControlService.CurrentEmployee();
	EndIf;

	If ValueIsFilled(Demand) And Not ValueIsFilled(Customer) Then
		DemandInfo = GetDemandHeaderInfo(Demand);
		If DemandInfo <> Undefined Then
			Customer = DemandInfo.Customer;
			If Not ValueIsFilled(Consultant) Then
				Consultant = DemandInfo.AssignedEmployee;
			EndIf;
		EndIf;
	EndIf;

	If MoneyConfirmed And Not AccessControlService.IsManagerRole() Then
		ShowUserMessage("Chỉ Quản lý kinh doanh (SalesManager) mới được tích xác nhận đã nhận tiền cọc (MoneyConfirmed).");
		Cancel = True;
		Return;
	EndIf;

	If WriteMode = DocumentWriteMode.Posting And Not AccessControlService.IsManagerRole() Then
		ShowUserMessage("Nhân viên tư vấn chỉ được lưu nháp phiếu cọc; Quản lý mới được ghi sổ (Post).");
		Cancel = True;
		Return;
	EndIf;

	If MoneyConfirmed And AccessControlService.IsManagerRole() Then
		If Not ValueIsFilled(ConfirmedBy) Then
			ConfirmedBy = AccessControlService.CurrentEmployee();
		EndIf;
		If Not ValueIsFilled(ConfirmedAt) Then
			ConfirmedAt = CurrentSessionDate();
		EndIf;
	EndIf;

EndProcedure

// Ghi sổ đặt cọc: khóa, kiểm tra, ghi ActiveReservations + VehicleAvailability, chuyển Deposited và phục hồi cơ hội (VD03).
//
Procedure Posting(Cancel, PostingMode)

	RegisterRecords.ActiveReservations.Write = True;
	RegisterRecords.VehicleAvailability.Write = True;

	SalesValidationService.AcquireVehicleAndDemandLock(Vehicle, Demand);

	DepositData = New Structure;
	DepositData.Insert("Demand", Demand);
	DepositData.Insert("Customer", Customer);
	DepositData.Insert("Vehicle", Vehicle);
	DepositData.Insert("AgreedPrice", AgreedPrice);
	DepositData.Insert("DepositAmount", DepositAmount);
	DepositData.Insert("ExpiresOn", ExpiresOn);
	DepositData.Insert("PaymentEvidence", PaymentEvidence);
	DepositData.Insert("MoneyConfirmed", MoneyConfirmed);

	Validation = SalesValidationService.ValidateDeposit(DepositData, PointInTime());
	If Not Validation.IsValid Then
		ShowUserMessage(Validation.ErrorMessage);
		Cancel = True;
		Return;
	EndIf;

	// 1. Ghi tăng cam kết trong ActiveReservations
	ResRecord = RegisterRecords.ActiveReservations.Add();
	ResRecord.RecordType = AccumulationRecordType.Receipt;
	ResRecord.Period = Date;
	ResRecord.Vehicle = Vehicle;
	ResRecord.Demand = Demand;
	ResRecord.BaseDeposit = Ref;
	ResRecord.ReservedQuantity = 1;

	// 2. Chuyển trạng thái xe sang Reserved
	AvailRecord = RegisterRecords.VehicleAvailability.Add();
	AvailRecord.Period = Date;
	AvailRecord.Vehicle = Vehicle;
	AvailRecord.Status = Enums.VehicleStatus.Reserved;
	AvailRecord.ListPrice = Validation.CurrentState.ListPrice;
	AvailRecord.ReleaseDate = Validation.CurrentState.ReleaseDate;
	AvailRecord.ChangedBy = ?(ValueIsFilled(ConfirmedBy), ConfirmedBy, AccessControlService.CurrentEmployee());

	RegisterRecords.ActiveReservations.Write();
	RegisterRecords.VehicleAvailability.Write();

	// 3. Chuyển nhu cầu sang Deposited và ghi lịch sử
	OpportunityService.ChangeStage(
		Demand,
		Enums.DemandStatus.Deposited,
		"Đặt cọc xe " + String(Vehicle),
		Undefined,
		Ref,
		True);

	// 4. Phục hồi cơ hội cho các khách khác cũng đang quan tâm xe này (MI02)
	MatchingInternalService.RecoverAffectedDemands(Vehicle, Demand, Ref);

	AccessControlService.WriteBusinessAudit(
		"VehicleDeposit",
		Ref,
		StrTemplate("Đặt cọc xe %1 cho nhu cầu %2, số tiền %3",
			String(Vehicle), String(Demand), DepositAmount));

EndProcedure

#EndRegion

#Region Private

Function GetDemandHeaderInfo(DemandRef)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Demands.Customer AS Customer,
	|	Demands.AssignedEmployee AS AssignedEmployee
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Ref = &DemandRef";
	Query.SetParameter("DemandRef", DemandRef);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Info = New Structure;
		Info.Insert("Customer", Selection.Customer);
		Info.Insert("AssignedEmployee", Selection.AssignedEmployee);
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
