&AtServer
Procedure OnCreateAtServer(Cancel, StandardProcessing)
	If ValueIsFilled(Object.Ref) Then
		LoadMatchingTableAtServer();
	EndIf;
	If Not AccessControlService.IsManagerRole() Then
		Items.AssignedEmployee.ReadOnly = True;
		Items.TransferDemand.Visible = False;
	EndIf;
EndProcedure

&AtClient
Procedure AfterWrite(WriteParameters)
	NotifyChanged(Type("CatalogRef.Caretasks"));
EndProcedure

&AtClient
Procedure FindVehicles(Command)
    If Modified Or Not ValueIsFilled(Object.Ref) Then
        If Not Write() Then
            Return;
        EndIf;
    EndIf;
    FindVehiclesAtServer();
    Items.Group1.CurrentPage = Items.Group3;
EndProcedure

&AtServer
Procedure FindVehiclesAtServer()
	MatchingService.FindVehiclesForDemand(Object.Ref);
	LoadMatchingTableAtServer();
EndProcedure

&AtClient
Procedure ConfirmInterest(Command)
	CurrentRow = Items.MatchingTable.CurrentData;
	If CurrentRow = Undefined Then
		ShowMessageBox(Undefined, "Vui lòng chọn một chiếc xe trong bảng Xe phù hợp.");
		Return;
	EndIf;
	UpdateInterestAtServer(CurrentRow.Vehicle, True);
EndProcedure

&AtClient
Procedure RejectVehicle(Command)
	CurrentRow = Items.MatchingTable.CurrentData;
	If CurrentRow = Undefined Then
		ShowMessageBox(Undefined, "Vui lòng chọn một chiếc xe trong bảng Xe phù hợp.");
		Return;
	EndIf;
	UpdateInterestAtServer(CurrentRow.Vehicle, False);
EndProcedure

&AtServer
Procedure UpdateInterestAtServer(VehicleRef, IsInterested)
	NewStatus = ?(IsInterested, Enums.MatchRelationStatus.Interested, Enums.MatchRelationStatus.Rejected);
	If OpportunityService.RegisterInterest(Object.Ref, VehicleRef, NewStatus) Then
		Read();
		LoadMatchingTableAtServer();
	EndIf;
EndProcedure

&AtClient
Procedure ChangeStage(Command)
    If Modified Or Not ValueIsFilled(Object.Ref) Then
        ShowMessageBox(Undefined, "Vui lòng bấm Save lưu nhu cầu trước khi chuyển giai đoạn.");
        Return;
    EndIf;
    StageList = GetAvailableStagesAtServer(Object.Stage);
    If StageList.Count() = 0 Then
        ShowMessageBox(Undefined, "Giai đoạn hiện tại không thể chuyển thủ công.");
        Return;
    EndIf;
    Callback = New NotifyDescription("AfterChooseNewStage", ThisObject);
    StageList.ShowChooseItem(Callback, "Chọn giai đoạn mới");
EndProcedure

&AtClient
Procedure AfterChooseNewStage(ChosenItem, AdditionalParameters) Export
    If ChosenItem = Undefined Then
        Return;
    EndIf;
    If ChosenItem.Value = PredefinedValue("Enum.DemandStatus.Lost") And Not ValueIsFilled(Object.LostReason) Then
        ShowMessageBox(Undefined, "Vui lòng chọn Lý do thất bại (LostReason) trước khi chuyển sang Đóng/Thất bại.");
        Return;
    EndIf;
    ChangeStageAtServer(ChosenItem.Value);
EndProcedure

&AtServer
Function GetAvailableStagesAtServer(CurrentStage)
    ResultList = New ValueList;
    Candidates = New Array;
    Candidates.Add(Enums.DemandStatus.New);
    Candidates.Add(Enums.DemandStatus.Consulting);
    Candidates.Add(Enums.DemandStatus.ViewingScheduled);
    Candidates.Add(Enums.DemandStatus.Negotiating);
    Candidates.Add(Enums.DemandStatus.Lost);
    For Each Candidate In Candidates Do
        If Candidate <> CurrentStage And OpportunityService.IsValidManualStageTransition(CurrentStage, Candidate) Then
            ResultList.Add(Candidate, String(Candidate));
        EndIf;
    EndDo;
    Return ResultList;
EndFunction

&AtServer
Procedure ChangeStageAtServer(NewStage)
    If OpportunityService.ChangeStage(Object.Ref, NewStage, "Cập nhật từ Form", Object.LostReason) Then
        Read();
    EndIf;
EndProcedure

&AtClient
Procedure TransferDemand(Command)
	If Not ValueIsFilled(Object.Ref) Or Not ValueIsFilled(Object.AssignedEmployee) Then
		ShowMessageBox(Undefined, "Vui lòng lưu nhu cầu và chọn Nhân viên tiếp nhận mới.");
		Return;
	EndIf;
	TransferDemandAtServer();
EndProcedure

&AtServer
Procedure TransferDemandAtServer()
	If OpportunityService.TransferDemand(Object.Ref, Object.AssignedEmployee, "Chuyển giao từ Form") Then
		Read();
	EndIf;
EndProcedure

&AtServer
Procedure LoadMatchingTableAtServer()
	Query = New Query;
	Query.Text =
	"SELECT
	|	Results.Vehicle AS Vehicle,
	|	Results.Score AS Score,
	|	Results.PriceSnapshot AS PriceSnapshot,
	|	Results.RelationStatus AS RelationStatus,
	|	Results.Eligible AS Eligible,
	|	Results.Explanation AS Explanation
	|FROM
	|	InformationRegister.MatchingResults AS Results
	|WHERE
	|	Results.Demand = &DemandRef
	|ORDER BY
	|	Results.Eligible DESC,
	|	Results.Score DESC";
	Query.SetParameter("DemandRef", Object.Ref);
	MatchingTable.Load(Query.Execute().Unload());
EndProcedure



#Region FormEventHandlers

&AtClient
Procedure OnOpen(Cancel)
	// Cập nhật trạng thái ẩn/hiện ngay khi vừa mở form (cả tạo mới lẫn mở bản ghi cũ)
	CapNhatHienThiTheoDieuKien();
EndProcedure

#EndRegion

#Region FormHeaderItemsEventHandlers

&AtClient
Procedure LimitMileageOnChange(Item)
	// Nếu bỏ tích giới hạn số km thì đặt lại MaxMileage về 0
	If Not Object.LimitMileage Then
		Object.MaxMileage = 0;
	EndIf;
	
	CapNhatHienThiTheoDieuKien();
EndProcedure

&AtClient
Procedure StageOnChange(Item)
	// Nếu không phải trạng thái Lost thì xóa trắng lý do thua
	If Object.Stage <> PredefinedValue("Enum.DemandStatus.Lost") Then
		Object.LostReason = PredefinedValue("Enum.LostReason.EmptyRef");
	EndIf;
	
	CapNhatHienThiTheoDieuKien();
EndProcedure

#EndRegion

#Region Private

&AtClient
Procedure CapNhatHienThiTheoDieuKien()
	
	// 1. Ẩn/hiện "Số km đã đi tối đa" theo checkbox "Có giới hạn số km?"
	Items.MaxMileage.Visible = Object.LimitMileage;
	
	// 2. Ẩn/hiện "Lý do thua" và "Lý do đóng nhu cầu" theo Trạng thái nhu cầu (Stage)
	LaTrangThaiThua = (Object.Stage = PredefinedValue("Enum.DemandStatus.Lost"));
	
	Items.LostReason.Visible = LaTrangThaiThua;
	Items.CloseNote.Visible  = LaTrangThaiThua;
	
	// 3. Khóa không cho người dùng sửa tay trường hệ thống DemandRevision
	Items.DemandRevision.ReadOnly = True;
	
EndProcedure

#EndRegion