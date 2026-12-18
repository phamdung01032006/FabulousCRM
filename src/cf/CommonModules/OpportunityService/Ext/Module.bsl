#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region Public

// Kiểm tra phép chuyển giai đoạn tư vấn hợp lệ trên giao diện người dùng.
// Hai trạng thái giao dịch Deposited và Won chỉ do luồng Posting xử lý nội bộ.
//
// Tham số:
//  FromStage - EnumRef.DemandStatus - Giai đoạn hiện tại.
//  ToStage   - EnumRef.DemandStatus - Giai đoạn muốn chuyển tới.
//
// Trả về:
//  Boolean - True nếu người dùng được phép chuyển giữa hai giai đoạn này.
//
Function IsValidManualStageTransition(FromStage, ToStage) Export

	If Not ValueIsFilled(ToStage) Then
		Return False;
	EndIf;

	If FromStage = ToStage Then
		Return True;
	EndIf;

	// Không cho chuyển tay sang Deposited hoặc Won
	If ToStage = Enums.DemandStatus.Deposited Or ToStage = Enums.DemandStatus.Won Then
		Return False;
	EndIf;

	// Nhu cầu đã Won hoặc đang Deposited không cho chuyển giai đoạn bằng tay
	If FromStage = Enums.DemandStatus.Won Or FromStage = Enums.DemandStatus.Deposited Then
		Return False;
	EndIf;

	Return True;

EndFunction

// Ghi một bản ghi lịch sử chuyển giai đoạn vào InformationRegister.OpportunityStageHistory (OS01).
//
// Tham số:
//  DemandRef  - CatalogRef.PurchaseDemands - Nhu cầu thay đổi giai đoạn.
//  FromStage  - EnumRef.DemandStatus       - Giai đoạn trước đó.
//  ToStage    - EnumRef.DemandStatus       - Giai đoạn mới.
//  Reason     - String                     - Lý do / ghi chú chuyển giai đoạn.
//  TriggerRef - DocumentRef / Undefined    - Chứng từ kích hoạt (nếu có).
//  ChangedBy  - CatalogRef.Employees       - Nhân viên thực hiện (mặc định CurrentEmployee).
//
Procedure WriteStageHistory(DemandRef, FromStage, ToStage, Reason = "", TriggerRef = Undefined, ChangedBy = Undefined) Export

	If Not ValueIsFilled(DemandRef) Or Not ValueIsFilled(ToStage) Then
		Return;
	EndIf;

	ActorRef = ?(ValueIsFilled(ChangedBy), ChangedBy, AccessControlService.CurrentEmployee());

	BeginTransaction();
	Try
		Lock = New DataLock;
		LockItem = Lock.Add("InformationRegister.OpportunityStageHistory");
		LockItem.Mode = DataLockMode.Exclusive;
		LockItem.SetValue("Demand", DemandRef);
		Lock.Lock();

		Query = New Query;
		Query.Text =
		"SELECT
		|	MAX(History.ChangeNo) AS MaxChangeNo
		|FROM
		|	InformationRegister.OpportunityStageHistory AS History
		|WHERE
		|	History.Demand = &DemandRef";
		Query.SetParameter("DemandRef", DemandRef);

		Selection = Query.Execute().Select();
		NextNo = 1;
		If Selection.Next() And ValueIsFilled(Selection.MaxChangeNo) Then
			NextNo = Selection.MaxChangeNo + 1;
		EndIf;

		RecordManager = InformationRegisters.OpportunityStageHistory.CreateRecordManager();
		RecordManager.Period = CurrentSessionDate();
		RecordManager.Demand = DemandRef;
		RecordManager.ChangeNo = NextNo;
		RecordManager.FromStage = FromStage;
		RecordManager.ToStage = ToStage;
		RecordManager.ChangedBy = ActorRef;
		RecordManager.Reason = Left(TrimAll(String(Reason)), 300);
		If ValueIsFilled(TriggerRef) Then
			RecordManager.TriggerRef = TriggerRef;
		EndIf;
		RecordManager.Write();

		CommitTransaction();
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.WriteStageHistory", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;
	
	SetPrivilegedMode(True);
	BeginTransaction();
	Try
	    // ... Khóa DataLock, truy vấn MAX(ChangeNo) và RecordManager.Write() ...
	    CommitTransaction();
	Except
	    RollbackTransaction();
	    SetPrivilegedMode(False);
	    WriteLogEvent("FabulousCRM.WriteStageHistory", EventLogLevel.Error, , , ErrorProcessing.DetailErrorDescription(ErrorInfo()));
	    Raise;
	EndTry;
	SetPrivilegedMode(False);

EndProcedure

// Chuyển giai đoạn nhu cầu và ghi lịch sử OpportunityStageHistory trong cùng giao dịch.
//
// Tham số:
//  DemandRef              - CatalogRef.PurchaseDemands - Nhu cầu cần chuyển giai đoạn.
//  NewStage               - EnumRef.DemandStatus       - Giai đoạn đích.
//  Reason                 - String                     - Lý do / ghi chú.
//  LostReason             - EnumRef.LostReason         - Bắt buộc khi NewStage = Lost.
//  TriggerRef             - DocumentRef / Undefined    - Chứng từ kích hoạt (nếu có).
//  AllowTransactionStages - Boolean                    - True khi gọi nội bộ từ Posting.
//
// Trả về:
//  Boolean - True nếu chuyển giai đoạn thành công.
//
Function ChangeStage(DemandRef, NewStage, Reason = "", LostReason = Undefined, TriggerRef = Undefined, AllowTransactionStages = False) Export

	If Not ValueIsFilled(DemandRef) Or Not ValueIsFilled(NewStage) Then
		Return False;
	EndIf;

	If Not AllowTransactionStages Then
		If Not AccessControlService.CheckDemandEditor(DemandRef) Then
			Return False;
		EndIf;
	EndIf;

	If NewStage = Enums.DemandStatus.Lost And Not ValueIsFilled(LostReason) Then
		ShowUserMessage("Vui lòng chọn lý do thất bại (LostReason) khi đóng nhu cầu.");
		Return False;
	EndIf;

	BeginTransaction();
	Try
		Lock = New DataLock;
		LockItem = Lock.Add("Catalog.PurchaseDemands");
		LockItem.Mode = DataLockMode.Exclusive;
		LockItem.SetValue("Ref", DemandRef);
		Lock.Lock();

		DemandObj = DemandRef.GetObject();
		OldStage = DemandObj.Stage;

		If OldStage = NewStage Then
			CommitTransaction();
			Return True;
		EndIf;

		If Not AllowTransactionStages And Not IsValidManualStageTransition(OldStage, NewStage) Then
			ShowUserMessage(StrTemplate("Không được phép chuyển giai đoạn từ %1 sang %2 bằng thao tác thủ công.",
				String(OldStage), String(NewStage)));
			RollbackTransaction();
			Return False;
		EndIf;

		// Chặn chuyển sang Lost nếu vẫn còn cam kết đặt cọc
		If NewStage = Enums.DemandStatus.Lost And HasActiveReservation(DemandRef) Then
			ShowUserMessage("Nhu cầu vẫn đang có cam kết đặt cọc hiệu lực, không thể đóng Lost.");
			RollbackTransaction();
			Return False;
		EndIf;

		DemandObj.Stage = NewStage;
		If NewStage = Enums.DemandStatus.Lost Then
			DemandObj.LostReason = LostReason;
			DemandObj.CloseNote = Left(TrimAll(String(Reason)), 500);
		EndIf;
		DemandObj.Write();

		WriteStageHistory(DemandRef, OldStage, NewStage, Reason, TriggerRef);

		If NewStage = Enums.DemandStatus.Lost Then
			CustomerCareService.CancelOpenTasks(DemandRef, Reason);
			CloseDemandMatchingRelations(DemandRef, TriggerRef);
		EndIf;

		AccessControlService.WriteBusinessAudit(
			"ChangeStage",
			DemandRef,
			StrTemplate("%1 -> %2. %3", String(OldStage), String(NewStage), TrimAll(String(Reason))));

		CommitTransaction();
		Return True;
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.ChangeStage", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndFunction

// Ghi nhận khách hàng quan tâm (Interested) hoặc từ chối (Rejected) một chiếc xe trong MatchingResults.
//
// Tham số:
//  DemandRef      - CatalogRef.PurchaseDemands  - Nhu cầu của khách.
//  VehicleRef     - CatalogRef.Vehicles         - Xe được đánh giá.
//  RelationStatus - EnumRef.MatchRelationStatus - Interested hoặc Rejected.
//  Note           - String                      - Ghi chú tương tác.
//
// Trả về:
//  Boolean - True nếu cập nhật thành công.
//
Function RegisterInterest(DemandRef, VehicleRef, RelationStatus, Note = "") Export

	If Not ValueIsFilled(DemandRef) Or Not ValueIsFilled(VehicleRef) Then
		ShowUserMessage("Vui lòng chọn đầy đủ Nhu cầu và Xe.");
		Return False;
	EndIf;

	If RelationStatus <> Enums.MatchRelationStatus.Interested
		And RelationStatus <> Enums.MatchRelationStatus.Rejected Then
		ShowUserMessage("Trạng thái quan hệ chỉ cho phép cập nhật thành Quan tâm (Interested) hoặc Từ chối (Rejected).");
		Return False;
	EndIf;

	If Not AccessControlService.CheckDemandEditor(DemandRef) Then
		Return False;
	EndIf;

	BeginTransaction();
	Try
		RecordManager = InformationRegisters.MatchingResults.CreateRecordManager();
		RecordManager.Demand = DemandRef;
		RecordManager.Vehicle = VehicleRef;
		RecordManager.Read();

		If Not RecordManager.Selected() Then
			ShowUserMessage("Chưa có kết quả đối sánh cho cặp Nhu cầu - Xe này. Hãy chạy Tìm xe phù hợp trước.");
			RollbackTransaction();
			Return False;
		EndIf;

		If RecordManager.RelationStatus = Enums.MatchRelationStatus.Reserved Then
			ShowUserMessage("Xe này đã được giữ cọc cho nhu cầu, không thể đổi sang trạng thái khác.");
			RollbackTransaction();
			Return False;
		EndIf;

		If RelationStatus = Enums.MatchRelationStatus.Interested And Not RecordManager.Eligible Then
			ShowUserMessage("Xe này hiện không còn khả dụng để ghi nhận quan tâm mới.");
			RollbackTransaction();
			Return False;
		EndIf;

		RecordManager.RelationStatus = RelationStatus;
		RecordManager.CalculatedAt = CurrentSessionDate();
		SetPrivilegedMode(True);
		Try
			RecordManager.Write();
		Except
			SetPrivilegedMode(False);
			Raise;
		EndTry;
		SetPrivilegedMode(False);

		// Nếu khách quan tâm mà nhu cầu còn ở New hoặc WaitingForVehicle -> chuyển sang Consulting
		If RelationStatus = Enums.MatchRelationStatus.Interested Then
			DemandStage = GetDemandStage(DemandRef);
			If DemandStage = Enums.DemandStatus.New Or DemandStage = Enums.DemandStatus.WaitingForVehicle Then
				ChangeStage(DemandRef, Enums.DemandStatus.Consulting,
					"Khách hàng xác nhận quan tâm xe " + String(VehicleRef));
			EndIf;
		EndIf;

		AccessControlService.WriteBusinessAudit(
			"RegisterInterest",
			DemandRef,
			StrTemplate("Xe: %1 -> %2. %3", String(VehicleRef), String(RelationStatus), TrimAll(String(Note))));

		CommitTransaction();
		Return True;
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.RegisterInterest", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndFunction

// Chuyển giao nhu cầu và toàn bộ nhiệm vụ đang mở sang nhân viên khác (chỉ SalesManager).
//
// Tham số:
//  DemandRef      - CatalogRef.PurchaseDemands - Nhu cầu cần chuyển giao.
//  NewEmployeeRef - CatalogRef.Employees       - Nhân viên tiếp nhận mới.
//  Reason         - String                     - Lý do chuyển giao.
//
// Trả về:
//  Boolean - True nếu chuyển giao thành công.
//
Function TransferDemand(DemandRef, NewEmployeeRef, Reason = "") Export

	If Not AccessControlService.CheckManagerAction(True,
		"Chỉ Quản lý kinh doanh (SalesManager) mới có quyền chuyển giao nhu cầu.") Then
		Return False;
	EndIf;

	If Not ValueIsFilled(DemandRef) Or Not ValueIsFilled(NewEmployeeRef) Then
		ShowUserMessage("Vui lòng chọn đầy đủ Nhu cầu và Nhân viên tiếp nhận.");
		Return False;
	EndIf;

	If Not IsEmployeeEligibleOwner(NewEmployeeRef) Then
		ShowUserMessage("Nhân viên được chọn phải đang hoạt động (Active) và được phép phụ trách nhu cầu (CanOwnDemand).");
		Return False;
	EndIf;

	BeginTransaction();
	Try
		DemandObj = DemandRef.GetObject();
		OldEmployee = DemandObj.AssignedEmployee;
		If OldEmployee <> NewEmployeeRef Then
			DemandObj.AssignedEmployee = NewEmployeeRef;
			DemandObj.Write();
			AccessControlService.WriteBusinessAudit(
				"TransferDemand",
				DemandRef,
				StrTemplate("Chuyển từ [%1] sang [%2]. %3", String(OldEmployee), String(NewEmployeeRef), TrimAll(String(Reason))));
		EndIf;

		CustomerCareService.RefreshOpenTaskOwners(DemandRef, NewEmployeeRef);

		CommitTransaction();
		Return True;
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.TransferDemand", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndFunction

// Gia hạn hiệu lực nhu cầu mua xe và tăng DemandRevision.
//
// Tham số:
//  DemandRef     - CatalogRef.PurchaseDemands - Nhu cầu cần gia hạn.
//  NewValidUntil - Date / Undefined           - Ngày hết hạn mới (mặc định cộng thêm DefaultDemandDays).
//  Reason        - String                     - Lý do gia hạn.
//
// Trả về:
//  Boolean - True nếu gia hạn thành công.
//
Function ExtendDemand(DemandRef, NewValidUntil = Undefined, Reason = "") Export

	If Not AccessControlService.CheckDemandEditor(DemandRef) Then
		Return False;
	EndIf;

	If Not ValueIsFilled(DemandRef) Then
		Return False;
	EndIf;

	DefaultDays = Constants.DefaultDemandDays.Get();
	If DefaultDays <= 0 Then
		DefaultDays = 30;
	EndIf;

	TargetDate = ?(ValueIsFilled(NewValidUntil), BegOfDay(NewValidUntil),
		BegOfDay(CurrentSessionDate()) + DefaultDays * 86400);

	If TargetDate < BegOfDay(CurrentSessionDate()) Then
		ShowUserMessage("Ngày gia hạn mới không được nhỏ hơn ngày hiện tại.");
		Return False;
	EndIf;

	BeginTransaction();
	Try
		DemandObj = DemandRef.GetObject();
		If DemandObj.Stage = Enums.DemandStatus.Won Or DemandObj.Stage = Enums.DemandStatus.Lost Then
			ShowUserMessage("Không thể gia hạn nhu cầu đã kết thúc (Won/Lost).");
			RollbackTransaction();
			Return False;
		EndIf;

		DemandObj.ValidUntil = TargetDate;
		DemandObj.DemandRevision = DemandObj.DemandRevision + 1;
		DemandObj.Write();

		AccessControlService.WriteBusinessAudit(
			"ExtendDemand",
			DemandRef,
			StrTemplate("Gia hạn đến %1 (Revision %2). %3",
				Format(TargetDate, "DF=dd/MM/yyyy"), DemandObj.DemandRevision, TrimAll(String(Reason))));

		CommitTransaction();
		Return True;
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.ExtendDemand", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndFunction

// Khôi phục hoặc đóng nhu cầu sau khi hủy cọc (gọi từ DepositCancellation.Posting).
//
// Tham số:
//  DemandRef       - CatalogRef.PurchaseDemands      - Nhu cầu gắn với phiếu đặt cọc bị hủy.
//  VehicleRef      - CatalogRef.Vehicles             - Xe trong phiếu đặt cọc bị hủy.
//  DemandContinues - Boolean                         - Khách còn tiếp tục nhu cầu mua xe hay không.
//  LossReason      - EnumRef.LostReason              - Bắt buộc nếu DemandContinues = False.
//  Reason          - String                          - Lý do hủy cọc.
//  TriggerRef      - DocumentRef.DepositCancellation - Chứng từ hủy cọc.
//
Procedure ProcessCancellation(DemandRef, VehicleRef, DemandContinues, LossReason = Undefined, Reason = "", TriggerRef = Undefined) Export

	If Not ValueIsFilled(DemandRef) Then
		Return;
	EndIf;

	BeginTransaction();
	Try
		// Đóng quan hệ đặt cọc cũ giữa Demand và Vehicle
		If ValueIsFilled(VehicleRef) Then
			RecordManager = InformationRegisters.MatchingResults.CreateRecordManager();
			RecordManager.Demand = DemandRef;
			RecordManager.Vehicle = VehicleRef;
			RecordManager.Read();
			If RecordManager.Selected() Then
				RecordManager.Eligible = False;
				RecordManager.RelationStatus = Enums.MatchRelationStatus.Closed;
				RecordManager.CalculatedAt = CurrentSessionDate();
				If ValueIsFilled(TriggerRef) Then
					RecordManager.TriggerRef = TriggerRef;
				EndIf;
				RecordManager.Write();
			EndIf;
		EndIf;

		If DemandContinues Then
			ChangeStage(DemandRef, Enums.DemandStatus.Negotiating,
				"Khôi phục nhu cầu sau hủy cọc: " + TrimAll(String(Reason)),
				Undefined, TriggerRef, True);
			CustomerCareService.EnsureTask(
				DemandRef,
				Catalogs.Vehicles.EmptyRef(),
				Enums.TaskReason.ReconfirmDemand,
				0,
				0,
				"CancelReconfirm:" + String(TriggerRef));
		Else
			ChangeStage(DemandRef, Enums.DemandStatus.Lost,
				"Đóng nhu cầu sau hủy cọc: " + TrimAll(String(Reason)),
				LossReason, TriggerRef, True);
		EndIf;

		CommitTransaction();
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.ProcessCancellation", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndProcedure

// Đóng nhu cầu thành công khi hoàn tất bán (gọi từ SalesCompletion.Posting).
//
// Tham số:
//  DemandRef  - CatalogRef.PurchaseDemands  - Nhu cầu hoàn tất giao dịch.
//  VehicleRef - CatalogRef.Vehicles         - Xe đã bán.
//  TriggerRef - DocumentRef.SalesCompletion - Chứng từ hoàn tất bán.
//
Procedure CompleteDemand(DemandRef, VehicleRef, TriggerRef = Undefined) Export

	If Not ValueIsFilled(DemandRef) Then
		Return;
	EndIf;

	BeginTransaction();
	Try
		ChangeStage(DemandRef, Enums.DemandStatus.Won,
			"Hoàn tất bán xe " + String(VehicleRef),
			Undefined, TriggerRef, True);

		CustomerCareService.CancelOpenTasks(DemandRef, "Nhu cầu đã hoàn tất bán.");
		CloseDemandMatchingRelations(DemandRef, TriggerRef, VehicleRef);

		AccessControlService.WriteBusinessAudit(
			"CompleteDemand",
			DemandRef,
			"Chốt thành công xe " + String(VehicleRef));

		CommitTransaction();
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.CompleteDemand", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndProcedure

// Đóng nhu cầu thất bại (Lost) theo thao tác của nhân viên / quản lý.
//
// Tham số:
//  DemandRef  - CatalogRef.PurchaseDemands - Nhu cầu đóng thất bại.
//  LostReason - EnumRef.LostReason         - Lý do thất bại.
//  CloseNote  - String                     - Diễn giải chi tiết.
//
// Trả về:
//  Boolean - True nếu đóng thành công.
//
Function CloseDemand(DemandRef, LostReason, CloseNote = "") Export

	Return ChangeStage(DemandRef, Enums.DemandStatus.Lost, CloseNote, LostReason);

EndFunction

#EndRegion

#Region Private

Function HasActiveReservation(DemandRef)

	Query = New Query;
	Query.Text =
	"SELECT
	|	SUM(Reservations.ReservedQuantityBalance) AS ReservedQty
	|FROM
	|	AccumulationRegister.ActiveReservations.Balance(, Demand = &DemandRef) AS Reservations";
	Query.SetParameter("DemandRef", DemandRef);

	Selection = Query.Execute().Select();
	If Selection.Next() And ValueIsFilled(Selection.ReservedQty) And Selection.ReservedQty > 0 Then
		Return True;
	EndIf;

	Return False;

EndFunction

Function GetDemandStage(DemandRef)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Demands.Stage AS Stage
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Ref = &DemandRef";
	Query.SetParameter("DemandRef", DemandRef);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return Selection.Stage;
	EndIf;

	Return Enums.DemandStatus.EmptyRef();

EndFunction

Function IsEmployeeEligibleOwner(EmployeeRef)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Employees.Active AS Active,
	|	Employees.CanOwnDemand AS CanOwnDemand,
	|	Employees.DeletionMark AS DeletionMark
	|FROM
	|	Catalog.Employees AS Employees
	|WHERE
	|	Employees.Ref = &EmployeeRef";
	Query.SetParameter("EmployeeRef", EmployeeRef);

	Selection = Query.Execute().Select();
	If Not Selection.Next() Then
		Return False;
	EndIf;

	Return (Not Selection.DeletionMark) And Selection.Active And Selection.CanOwnDemand;

EndFunction

Procedure CloseDemandMatchingRelations(DemandRef, TriggerRef = Undefined, KeepReservedVehicleRef = Undefined)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Results.Vehicle AS Vehicle
	|FROM
	|	InformationRegister.MatchingResults AS Results
	|WHERE
	|	Results.Demand = &DemandRef
	|	AND (Results.Eligible = TRUE OR Results.RelationStatus <> VALUE(Enum.MatchRelationStatus.Closed))";
	Query.SetParameter("DemandRef", DemandRef);

	Now = CurrentSessionDate();
	Selection = Query.Execute().Select();
	While Selection.Next() Do
		RecordManager = InformationRegisters.MatchingResults.CreateRecordManager();
		RecordManager.Demand = DemandRef;
		RecordManager.Vehicle = Selection.Vehicle;
		RecordManager.Read();
		If Not RecordManager.Selected() Then
			Continue;
		EndIf;

		RecordManager.Eligible = False;
		If ValueIsFilled(KeepReservedVehicleRef) And Selection.Vehicle = KeepReservedVehicleRef Then
			RecordManager.RelationStatus = Enums.MatchRelationStatus.Reserved;
		Else
			RecordManager.RelationStatus = Enums.MatchRelationStatus.Closed;
		EndIf;
		RecordManager.CalculatedAt = Now;
		If ValueIsFilled(TriggerRef) Then
			RecordManager.TriggerRef = TriggerRef;
		EndIf;
		RecordManager.Write();
	EndDo;

EndProcedure

Procedure ShowUserMessage(Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Message();

EndProcedure

#EndRegion

#EndIf
