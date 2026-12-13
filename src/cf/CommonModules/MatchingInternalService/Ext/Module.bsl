#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region Public

// Đối sánh ngược tự động khi trạng thái mở bán của xe thay đổi (MI01).
// Được gọi từ VehicleRelease.ObjectModule.Posting hoặc DepositCancellation.ObjectModule.Posting.
// Không trả dữ liệu khách hàng về form nguồn xe.
//
// Tham số:
//  VehicleRef - CatalogRef.Vehicles                  - Xe vừa thay đổi trạng thái.
//  NewState   - Structure hoặc EnumRef.VehicleStatus - Trạng thái mới (nên truyền Structure(Status, ListPrice)).
//  TriggerRef - DocumentRef / Undefined              - Chứng từ kích hoạt.
//
Procedure ProcessVehicleAvailabilityChange(VehicleRef, NewState, TriggerRef = Undefined) Export

	If Not ValueIsFilled(VehicleRef) Then
		Return;
	EndIf;

	If Not AccessControlService.CheckVehicleEditor(False) Then
		Raise "Không có quyền kích hoạt đối sánh nguồn xe.";
	EndIf;

	StateStructure = NormalizeVehicleState(VehicleRef, NewState);
	MatchedCount = 0;
	TaskCount = 0;

	SetPrivilegedMode(True);
	Try
		If StateStructure.Status = Enums.VehicleStatus.Available Then
			DemandsTable = MatchingService.FindDemandsForVehicle(VehicleRef, StateStructure);
			MatchedDemands = New Array;

			For Each Row In DemandsTable Do
				MatchedDemands.Add(Row.Demand);
				MatchingService.SaveMatchingResult(
					Row.Demand,
					VehicleRef,
					Row.ScoreResult,
					Row.PriceSnapshot,
					Row.DemandRevision,
					True,
					TriggerRef);
				MatchedCount = MatchedCount + 1;

				OriginKey = StrTemplate("Match:%1:%2:%3",
					String(TriggerRef), String(Row.Demand), String(VehicleRef));
				TaskRef = CustomerCareService.EnsureTask(
					Row.Demand,
					VehicleRef,
					Enums.TaskReason.NewVehicleMatch,
					Row.Score,
					Row.DemandRevision,
					OriginKey,
					Undefined,
					Row.AssignedEmployee);
				If ValueIsFilled(TaskRef) Then
					TaskCount = TaskCount + 1;
				EndIf;
			EndDo;

			// Đánh dấu Eligible = False cho các nhu cầu trước đây từng khớp xe này nhưng nay không còn đạt
			MarkVehicleMatchesIneligible(VehicleRef, MatchedDemands, TriggerRef);
		Else
			// Xe không còn Available (Suspended / Reserved / Sold) -> đóng hiệu lực gợi ý của xe này
			MarkVehicleMatchesIneligible(VehicleRef, Undefined, TriggerRef);
		EndIf;

		AccessControlService.WriteBusinessAudit(
			"ReverseMatch",
			VehicleRef,
			StrTemplate("Trạng thái: %1; Khớp: %2 nhu cầu; Nhiệm vụ xử lý: %3",
				String(StateStructure.Status), MatchedCount, TaskCount));
	Except
		SetPrivilegedMode(False);
		WriteLogEvent("FabulousCRM.ReverseMatch", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;
	SetPrivilegedMode(False);

EndProcedure

// Phục hồi cơ hội cho các khách hàng khác khi xe bị đặt cọc hoặc tạm ngừng bán (MI02).
// Được gọi từ VehicleDeposit.ObjectModule.Posting hoặc VehicleRelease.ObjectModule.Posting (khi ngừng bán).
//
// Tham số:
//  VehicleRef        - CatalogRef.Vehicles                  - Xe vừa bị khóa / ngừng bán.
//  ReservedDemandRef - CatalogRef.PurchaseDemands / Undefined - Nhu cầu vừa đặt cọc thành công (nếu có).
//  TriggerRef        - DocumentRef / Undefined              - Chứng từ kích hoạt.
//
Procedure RecoverAffectedDemands(VehicleRef, ReservedDemandRef = Undefined, TriggerRef = Undefined) Export

	If Not ValueIsFilled(VehicleRef) Then
		Return;
	EndIf;

	If Not AccessControlService.CheckVehicleEditor(False) Then
		Raise "Không có quyền thực hiện phục hồi cơ hội.";
	EndIf;

	RecoveredCount = 0;
	WaitingCount = 0;

	SetPrivilegedMode(True);
	Try
		// 1. Cập nhật quan hệ của chính nhu cầu đặt cọc thành Reserved (nếu có)
		If ValueIsFilled(ReservedDemandRef) Then
			MarkDemandReservedForVehicle(ReservedDemandRef, VehicleRef, TriggerRef);
		EndIf;

		// 2. Lấy danh sách các nhu cầu khác bị ảnh hưởng từ MatchingResults của VehicleRef
		Query = New Query;
		Query.Text =
		"SELECT
		|	Results.Demand AS Demand,
		|	Results.RelationStatus AS RelationStatus,
		|	Demands.Stage AS Stage,
		|	Demands.DemandRevision AS DemandRevision
		|FROM
		|	InformationRegister.MatchingResults AS Results
		|		INNER JOIN Catalog.PurchaseDemands AS Demands
		|		ON Results.Demand = Demands.Ref
		|			AND NOT Demands.DeletionMark
		|WHERE
		|	Results.Vehicle = &VehicleRef
		|	AND Results.Demand <> &ReservedDemandRef
		|	AND (Results.Eligible = TRUE
		|		OR Results.RelationStatus = VALUE(Enum.MatchRelationStatus.Interested))";
		Query.SetParameter("VehicleRef", VehicleRef);
		Query.SetParameter("ReservedDemandRef",
			?(ValueIsFilled(ReservedDemandRef), ReservedDemandRef, Catalogs.PurchaseDemands.EmptyRef()));

		Now = CurrentSessionDate();
		Selection = Query.Execute().Select();

		While Selection.Next() Do
			// Đánh dấu Eligible = False nhưng giữ nguyên RelationStatus = Interested để truy vết
			RecordManager = InformationRegisters.MatchingResults.CreateRecordManager();
			RecordManager.Demand = Selection.Demand;
			RecordManager.Vehicle = VehicleRef;
			RecordManager.Read();
			If RecordManager.Selected() Then
				RecordManager.Eligible = False;
				RecordManager.CalculatedAt = Now;
				If ValueIsFilled(TriggerRef) Then
					RecordManager.TriggerRef = TriggerRef;
				EndIf;
				RecordManager.Write();
			EndIf;

			// Hủy nhiệm vụ cũ gắn với chiếc xe vừa hết khả dụng
			CustomerCareService.CancelOpenTasks(
				Selection.Demand,
				"Xe đã được khách khác đặt cọc hoặc ngừng mở bán.",
				VehicleRef);

			// Chỉ phục hồi cơ hội cho khách đã từng quan tâm và nhu cầu còn mở
			If Selection.RelationStatus <> Enums.MatchRelationStatus.Interested Then
				Continue;
			EndIf;
			If Selection.Stage = Enums.DemandStatus.Won
				Or Selection.Stage = Enums.DemandStatus.Lost
				Or Selection.Stage = Enums.DemandStatus.Deposited Then
				Continue;
			EndIf;

			Alternatives = MatchingService.FindVehiclesForDemand(Selection.Demand, TriggerRef);
			If Alternatives.Count() > 0 Then
				BestMatch = Alternatives[0];
				OriginKey = StrTemplate("Recover:%1:%2:%3",
					String(TriggerRef), String(Selection.Demand), String(BestMatch.Vehicle));
				CustomerCareService.EnsureTask(
					Selection.Demand,
					BestMatch.Vehicle,
					Enums.TaskReason.ReplacementVehicle,
					BestMatch.Score,
					BestMatch.DemandRevision,
					OriginKey);
				RecoveredCount = RecoveredCount + 1;
			Else
				If Selection.Stage <> Enums.DemandStatus.WaitingForVehicle
					And Selection.Stage <> Enums.DemandStatus.New Then
					OpportunityService.ChangeStage(
						Selection.Demand,
						Enums.DemandStatus.WaitingForVehicle,
						"Xe quan tâm không còn khả dụng và chưa có xe thay thế phù hợp.",
						Undefined,
						TriggerRef,
						True);
				EndIf;
				OriginKey = StrTemplate("Wait:%1:%2", String(TriggerRef), String(Selection.Demand));
				CustomerCareService.EnsureTask(
					Selection.Demand,
					Catalogs.Vehicles.EmptyRef(),
					Enums.TaskReason.ReconfirmDemand,
					0,
					Selection.DemandRevision,
					OriginKey);
				WaitingCount = WaitingCount + 1;
			EndIf;
		EndDo;

		AccessControlService.WriteBusinessAudit(
			"RecoverDemands",
			VehicleRef,
			StrTemplate("Tìm xe thay thế: %1 khách; Chuyển chờ xe mới: %2 khách",
				RecoveredCount, WaitingCount));
	Except
		SetPrivilegedMode(False);
		WriteLogEvent("FabulousCRM.RecoverDemands", EventLogLevel.Error, , ,
			ErrorProcessing.DetailErrorDescription(ErrorInfo()));
		Raise;
	EndTry;
	SetPrivilegedMode(False);

EndProcedure

#EndRegion

#Region Private

Function NormalizeVehicleState(VehicleRef, NewState)

	If TypeOf(NewState) = Type("Structure") Then
		Return NewState;
	EndIf;

	Current = SalesValidationService.GetVehicleState(VehicleRef);
	If TypeOf(NewState) = Type("EnumRef.VehicleStatus") Then
		Current.Status = NewState;
	EndIf;
	Return Current;

EndFunction

Procedure MarkDemandReservedForVehicle(DemandRef, VehicleRef, TriggerRef = Undefined)

	RecordManager = InformationRegisters.MatchingResults.CreateRecordManager();
	RecordManager.Demand = DemandRef;
	RecordManager.Vehicle = VehicleRef;
	RecordManager.Read();
	If Not RecordManager.Selected() Then
		Return;
	EndIf;

	RecordManager.Eligible = False;
	RecordManager.RelationStatus = Enums.MatchRelationStatus.Reserved;
	RecordManager.CalculatedAt = CurrentSessionDate();
	If ValueIsFilled(TriggerRef) Then
		RecordManager.TriggerRef = TriggerRef;
	EndIf;
	RecordManager.Write();

EndProcedure

Procedure MarkVehicleMatchesIneligible(VehicleRef, ExcludeDemands = Undefined, TriggerRef = Undefined)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Results.Demand AS Demand
	|FROM
	|	InformationRegister.MatchingResults AS Results
	|WHERE
	|	Results.Vehicle = &VehicleRef
	|	AND Results.Eligible = TRUE";
	Query.SetParameter("VehicleRef", VehicleRef);

	Now = CurrentSessionDate();
	Selection = Query.Execute().Select();
	While Selection.Next() Do
		If ExcludeDemands <> Undefined And ExcludeDemands.Find(Selection.Demand) <> Undefined Then
			Continue;
		EndIf;

		RecordManager = InformationRegisters.MatchingResults.CreateRecordManager();
		RecordManager.Demand = Selection.Demand;
		RecordManager.Vehicle = VehicleRef;
		RecordManager.Read();
		If Not RecordManager.Selected() Then
			Continue;
		EndIf;

		RecordManager.Eligible = False;
		RecordManager.CalculatedAt = Now;
		If ValueIsFilled(TriggerRef) Then
			RecordManager.TriggerRef = TriggerRef;
		EndIf;
		RecordManager.Write();
	EndDo;

EndProcedure

#EndRegion

#EndIf

