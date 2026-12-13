#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region Public

// Tạo nhiệm vụ chăm sóc hoặc cập nhật nhiệm vụ tương đương đang mở để tránh trùng lặp (T01).
//
// Tham số:
//  DemandRef        - CatalogRef.PurchaseDemands - Nhu cầu mua xe liên quan.
//  VehicleRef       - CatalogRef.Vehicles        - Xe liên quan (có thể rỗng với nhiệm vụ chung).
//  Reason           - EnumRef.TaskReason         - Lý do phát sinh nhiệm vụ.
//  Score            - Number                     - Điểm đối sánh (0..100).
//  DemandRevision   - Number                     - Phiên bản tiêu chí nhu cầu tại thời điểm giao việc.
//  OriginKey        - String                     - Khóa nhận diện sự kiện phát sinh (chống tạo trùng).
//  DueAt            - Date / Undefined           - Hạn xử lý (mặc định +24h từ hiện tại).
//  AssignedEmployee - CatalogRef.Employees       - Nhân viên phụ trách (mặc định lấy từ Demand).
//
// Trả về:
//  CatalogRef.Caretasks - Tham chiếu nhiệm vụ đã tạo mới hoặc cập nhật.
//
Function EnsureTask(DemandRef, VehicleRef, Reason, Score = 0, DemandRevision = 0, OriginKey = "", DueAt = Undefined, AssignedEmployee = Undefined) Export

	If Not ValueIsFilled(DemandRef) Or Not ValueIsFilled(Reason) Then
		Return Catalogs.Caretasks.EmptyRef();
	EndIf;

	NormalizedOriginKey = Left(TrimAll(String(OriginKey)), 160);
	Now = CurrentSessionDate();
	DefaultDueAt = Now + 86400; // +1 ngày
	TargetDueAt = ?(ValueIsFilled(DueAt), DueAt, DefaultDueAt);
	If TargetDueAt < Now Then
		TargetDueAt = Now;
	EndIf;

	BeginTransaction();
	Try
		// Khóa theo nhu cầu để hai sự kiện đồng thời không sinh nhiệm vụ trùng
		Lock = New DataLock;
		LockItem = Lock.Add("Catalog.PurchaseDemands");
		LockItem.Mode = DataLockMode.Exclusive;
		LockItem.SetValue("Ref", DemandRef);
		Lock.Lock();

		// 1. Nếu có OriginKey đã xử lý trước đó thì dùng lại / cập nhật
		If ValueIsFilled(NormalizedOriginKey) Then
			ExistingByOrigin = FindTaskByOriginKey(NormalizedOriginKey);
			If ValueIsFilled(ExistingByOrigin) Then
				TaskObj = ExistingByOrigin.GetObject();
				If TaskObj.Status = Enums.TaskStatus.Pending Or TaskObj.Status = Enums.TaskStatus.InProgress Then
					TaskObj.Score = Score;
					TaskObj.DemandRevision = DemandRevision;
					If ValueIsFilled(DueAt) And DueAt >= TaskObj.CreatedAt Then
						TaskObj.DueAt = DueAt;
					EndIf;
					TaskObj.Write();
				EndIf;
				CommitTransaction();
				Return TaskObj.Ref;
			EndIf;
		EndIf;

		// 2. Tìm nhiệm vụ tương đương đang mở (cùng Demand + Reason + RelatedVehicle)
		EquivalentTaskRef = FindOpenEquivalentTask(DemandRef, VehicleRef, Reason);
		If ValueIsFilled(EquivalentTaskRef) Then
			TaskObj = EquivalentTaskRef.GetObject();
			TaskObj.Score = Score;
			TaskObj.DemandRevision = DemandRevision;
			If ValueIsFilled(NormalizedOriginKey) Then
				TaskObj.OriginKey = NormalizedOriginKey;
			EndIf;
			If ValueIsFilled(DueAt) And DueAt >= TaskObj.CreatedAt Then
				TaskObj.DueAt = DueAt;
			EndIf;
			TaskObj.Write();
			CommitTransaction();
			Return TaskObj.Ref;
		EndIf;

		// 3. Tạo nhiệm vụ mới
		OwnerRef = AssignedEmployee;
		If Not ValueIsFilled(OwnerRef) Then
			OwnerRef = GetDemandAssignedEmployee(DemandRef);
		EndIf;

		TaskObj = Catalogs.Caretasks.CreateItem();
		TaskObj.Description = BuildTaskDescription(DemandRef, VehicleRef, Reason);
		TaskObj.Demand = DemandRef;
		TaskObj.AssignedEmployee = OwnerRef;
		If ValueIsFilled(VehicleRef) Then
			TaskObj.RelatedVehicle = VehicleRef;
		EndIf;
		TaskObj.Reason = Reason;
		TaskObj.Score = Score;
		TaskObj.CreatedAt = Now;
		TaskObj.DueAt = TargetDueAt;
		TaskObj.Status = Enums.TaskStatus.Pending;
		TaskObj.DemandRevision = DemandRevision;
		TaskObj.OriginKey = NormalizedOriginKey;
		TaskObj.Write();

		CommitTransaction();
		Return TaskObj.Ref;
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.EnsureTask", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndFunction

// Tạo hoặc cập nhật nhiệm vụ theo lịch liên hệ tiếp theo từ một hoạt động chăm sóc (CA02).
//
// Tham số:
//  ActivityRef - CatalogRef.CareActivities - Hoạt động chăm sóc vừa ghi.
//
// Trả về:
//  CatalogRef.Caretasks - Nhiệm vụ đã tạo/cập nhật, hoặc EmptyRef nếu không có lịch hẹn.
//
Function CreateFollowUpTask(ActivityRef) Export

	If Not ValueIsFilled(ActivityRef) Then
		Return Catalogs.Caretasks.EmptyRef();
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT
	|	Activities.Demand AS Demand,
	|	Activities.Employee AS Employee,
	|	Activities.Vehicle AS Vehicle,
	|	Activities.NextContactAt AS NextContactAt,
	|	Activities.DeletionMark AS DeletionMark
	|FROM
	|	Catalog.CareActivities AS Activities
	|WHERE
	|	Activities.Ref = &ActivityRef";
	Query.SetParameter("ActivityRef", ActivityRef);

	Selection = Query.Execute().Select();
	If Not Selection.Next() Or Selection.DeletionMark Or Not ValueIsFilled(Selection.NextContactAt) Then
		Return Catalogs.Caretasks.EmptyRef();
	EndIf;

	OriginKey = "FollowUp:" + String(ActivityRef.UUID());
	Return EnsureTask(
		Selection.Demand,
		Selection.Vehicle,
		Enums.TaskReason.ScheduledFollowUp,
		0,
		0,
		OriginKey,
		Selection.NextContactAt,
		Selection.Employee);

EndFunction

// Chuyển nhiệm vụ từ Pending sang InProgress (T02).
//
// Tham số:
//  TaskRef - CatalogRef.Caretasks - Nhiệm vụ cần bắt đầu thực hiện.
//
// Trả về:
//  Boolean - True nếu chuyển trạng thái thành công.
//
Function StartTask(TaskRef) Export

	If Not AccessControlService.CheckTaskExecutor(TaskRef) Then
		Return False;
	EndIf;

	BeginTransaction();
	Try
		TaskObj = TaskRef.GetObject();
		If TaskObj.Status <> Enums.TaskStatus.Pending Then
			ShowUserMessage("Chỉ có thể bắt đầu nhiệm vụ đang ở trạng thái Chờ xử lý (Pending).");
			RollbackTransaction();
			Return False;
		EndIf;

		TaskObj.Status = Enums.TaskStatus.InProgress;
		TaskObj.Write();
		AccessControlService.WriteBusinessAudit("StartTask", TaskRef, "Bắt đầu thực hiện nhiệm vụ.");
		CommitTransaction();
		Return True;
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.StartTask", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndFunction

// Hoàn thành nhiệm vụ chăm sóc và ghi nhận kết quả (T02).
//
// Tham số:
//  TaskRef - CatalogRef.Caretasks - Nhiệm vụ cần hoàn thành.
//  Result  - String               - Kết quả xử lý nhiệm vụ (bắt buộc).
//
// Trả về:
//  Boolean - True nếu hoàn thành thành công.
//
Function CompleteTask(TaskRef, Result) Export

	If Not AccessControlService.CheckTaskExecutor(TaskRef) Then
		Return False;
	EndIf;

	CleanResult = Left(TrimAll(String(Result)), 500);
	If Not ValueIsFilled(CleanResult) Then
		ShowUserMessage("Vui lòng nhập kết quả xử lý trước khi hoàn thành nhiệm vụ.");
		Return False;
	EndIf;

	BeginTransaction();
	Try
		TaskObj = TaskRef.GetObject();
		If TaskObj.Status <> Enums.TaskStatus.Pending And TaskObj.Status <> Enums.TaskStatus.InProgress Then
			ShowUserMessage("Chỉ có thể hoàn thành nhiệm vụ đang mở (Pending hoặc InProgress).");
			RollbackTransaction();
			Return False;
		EndIf;

		TaskObj.Status = Enums.TaskStatus.Completed;
		TaskObj.Result = CleanResult;
		TaskObj.CompletedAt = CurrentSessionDate();
		TaskObj.Write();

		AccessControlService.WriteBusinessAudit("CompleteTask", TaskRef, CleanResult);
		CommitTransaction();
		Return True;
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.CompleteTask", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndFunction

// Đóng (hủy) các nhiệm vụ đang mở của một nhu cầu khi không còn cần thiết.
//
// Tham số:
//  DemandRef      - CatalogRef.PurchaseDemands - Nhu cầu cần đóng nhiệm vụ.
//  ReasonNote     - String                     - Lý do hủy nhiệm vụ.
//  RelatedVehicle - CatalogRef.Vehicles / Undefined - Nếu truyền thì chỉ hủy nhiệm vụ gắn với xe đó.
//
Procedure CancelOpenTasks(DemandRef, ReasonNote = "", RelatedVehicle = Undefined) Export

	If Not ValueIsFilled(DemandRef) Then
		Return;
	EndIf;

	QueryText =
	"SELECT
	|	Tasks.Ref AS Ref
	|FROM
	|	Catalog.Caretasks AS Tasks
	|WHERE
	|	Tasks.Demand = &DemandRef
	|	AND NOT Tasks.DeletionMark
	|	AND Tasks.Status IN (VALUE(Enum.TaskStatus.Pending), VALUE(Enum.TaskStatus.InProgress))";

	If ValueIsFilled(RelatedVehicle) Then
		QueryText = QueryText + "
		|	AND Tasks.RelatedVehicle = &RelatedVehicle";
	EndIf;

	Query = New Query;
	Query.Text = QueryText;
	Query.SetParameter("DemandRef", DemandRef);
	If ValueIsFilled(RelatedVehicle) Then
		Query.SetParameter("RelatedVehicle", RelatedVehicle);
	EndIf;

	Selection = Query.Execute().Select();
	Now = CurrentSessionDate();
	NoteText = Left(TrimAll(String(ReasonNote)), 500);
	If Not ValueIsFilled(NoteText) Then
		NoteText = "Tự động đóng nhiệm vụ do thay đổi trạng thái cơ hội.";
	EndIf;

	BeginTransaction();
	Try
		While Selection.Next() Do
			TaskObj = Selection.Ref.GetObject();
			TaskObj.Status = Enums.TaskStatus.Cancelled;
			If Not ValueIsFilled(TaskObj.Result) Then
				TaskObj.Result = NoteText;
			EndIf;
			TaskObj.CompletedAt = Now;
			TaskObj.Write();
		EndDo;
		CommitTransaction();
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.CancelOpenTasks", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndProcedure

// Cập nhật người phụ trách cho toàn bộ nhiệm vụ đang mở khi chuyển giao nhu cầu.
//
// Tham số:
//  DemandRef      - CatalogRef.PurchaseDemands - Nhu cầu được chuyển giao.
//  NewEmployeeRef - CatalogRef.Employees       - Nhân viên phụ trách mới.
//
Procedure RefreshOpenTaskOwners(DemandRef, NewEmployeeRef) Export

	If Not ValueIsFilled(DemandRef) Or Not ValueIsFilled(NewEmployeeRef) Then
		Return;
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT
	|	Tasks.Ref AS Ref
	|FROM
	|	Catalog.Caretasks AS Tasks
	|WHERE
	|	Tasks.Demand = &DemandRef
	|	AND NOT Tasks.DeletionMark
	|	AND Tasks.Status IN (VALUE(Enum.TaskStatus.Pending), VALUE(Enum.TaskStatus.InProgress))";
	Query.SetParameter("DemandRef", DemandRef);

	Selection = Query.Execute().Select();

	BeginTransaction();
	Try
		While Selection.Next() Do
			TaskObj = Selection.Ref.GetObject();
			If TaskObj.AssignedEmployee <> NewEmployeeRef Then
				TaskObj.AssignedEmployee = NewEmployeeRef;
				TaskObj.Write();
			EndIf;
		EndDo;
		CommitTransaction();
	Except
		RollbackTransaction();
		WriteLogEvent("FabulousCRM.RefreshOpenTaskOwners", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;

EndProcedure

#EndRegion

#Region Private

Function FindTaskByOriginKey(OriginKey)

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Tasks.Ref AS Ref
	|FROM
	|	Catalog.Caretasks AS Tasks
	|WHERE
	|	Tasks.OriginKey = &OriginKey
	|	AND NOT Tasks.DeletionMark";
	Query.SetParameter("OriginKey", OriginKey);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return Selection.Ref;
	EndIf;

	Return Catalogs.Caretasks.EmptyRef();

EndFunction

Function FindOpenEquivalentTask(DemandRef, VehicleRef, Reason)

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Tasks.Ref AS Ref
	|FROM
	|	Catalog.Caretasks AS Tasks
	|WHERE
	|	Tasks.Demand = &DemandRef
	|	AND Tasks.Reason = &Reason
	|	AND Tasks.RelatedVehicle = &RelatedVehicle
	|	AND NOT Tasks.DeletionMark
	|	AND Tasks.Status IN (VALUE(Enum.TaskStatus.Pending), VALUE(Enum.TaskStatus.InProgress))";
	Query.SetParameter("DemandRef", DemandRef);
	Query.SetParameter("Reason", Reason);
	Query.SetParameter("RelatedVehicle",
		?(ValueIsFilled(VehicleRef), VehicleRef, Catalogs.Vehicles.EmptyRef()));

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return Selection.Ref;
	EndIf;

	Return Catalogs.Caretasks.EmptyRef();

EndFunction

Function GetDemandAssignedEmployee(DemandRef)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Demands.AssignedEmployee AS AssignedEmployee
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Ref = &DemandRef";
	Query.SetParameter("DemandRef", DemandRef);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return Selection.AssignedEmployee;
	EndIf;

	Return Catalogs.Employees.EmptyRef();

EndFunction

Function BuildTaskDescription(DemandRef, VehicleRef, Reason)

	ReasonText = String(Reason);
	VehicleText = ?(ValueIsFilled(VehicleRef), " - " + String(VehicleRef), "");
	DemandText = String(DemandRef);

	Return Left(StrTemplate("[%1]%2 (%3)", ReasonText, VehicleText, DemandText), 150);

EndFunction

Procedure ShowUserMessage(Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Message();

EndProcedure

#EndRegion

#EndIf
